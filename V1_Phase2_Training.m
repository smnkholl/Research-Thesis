%% ============================================================
%  V1_Phase2_Training.m
%  Phase 2: KI-Modelle trainieren
%  Phase 2: Train the neural-network models
%
%  Laedt   / Loads:  Phase1_*.mat (neueste / most recent)
%  Speichert / Saves: Phase2_<timestamp>.mat (nur Netze / networks only)
%
%  Erzeugt bis zu 20 Netze:
%  Produces up to 20 networks:
%    - 3 Architekturen: GRU, LSTM, NARX (causal 1-D Conv)
%    - 3 Targets: AI-only, Residuum zu STM (rs), Residuum zu DTM (rd)
%    - 2 Target-Varianten: raw (ungefiltert) und smo (movmean-geglaettet)
%
%  Namensschema der Netze / naming scheme:
%    <arch>_<kind>_<variant>     kind in {ao, rs, rd}     variant in {raw, smo}
%% ============================================================
clear; clc; close all;

fprintf('=== PHASE 2: KI-Training ===\n');
fprintf('Startzeit: %s\n\n', datestr(now));

%% ================================================================
%  PHASE 1 LADEN / LOAD PHASE 1
%% ================================================================
project_root = "your_root";
save_dir     = fullfile(project_root, "03_Results");

% Neueste Phase1-Datei finden / find newest Phase1 file
files = dir(fullfile(save_dir, 'Phase1_*.mat'));
if isempty(files)
    error('Keine Phase1_*.mat gefunden! Zuerst V6_Phase1_DataPhysics.m ausfuehren.');
end
[~, idx] = max([files.datenum]);
phase1_file = fullfile(save_dir, files(idx).name);
fprintf('Lade: %s\n', phase1_file);
load(phase1_file);

fprintf('  Abtastrate: %d Hz\n', round(fs));
fprintf('  Horizont: %d Schritte (%.1f s)\n', horizon, horizon_s);
fprintf('  Train-Samples: %d\n\n', N_tr);

%% ================================================================
%  KI-TRAINING / NN TRAINING
%% ================================================================
fprintf('[1/1] KI-Training...\n');

% Features: aktueller Fahrzustand + NAECHSTER Lenkwinkel (1-Schritt-Praediktion)
% Features: current vehicle state + NEXT steering input (one-step prediction)
%   X(k) = [vx(k), vy(k), r(k), delta(k+1)]
%   Y(k) = [vx(k+1), vy(k+1), r(k+1)]
Xf     = [D_tr.vx(1:N_tr-1), D_tr.vy(1:N_tr-1), D_tr.r(1:N_tr-1), D_tr.delta(2:N_tr)];
Yt_raw = [D_tr.vx(2:N_tr),   D_tr.vy(2:N_tr),   D_tr.r(2:N_tr)];

% Smooth-Variante: gleitender Mittelwert als Target (frequenzabhaengig!)
% Smooth variant: moving-average target. NOTE: the window is in samples
% and therefore NOT frequency-invariant across different sampling rates.
Yt_smo = movmean(Yt_raw, ai.smooth_w, 1);

% Residual-Targets: Differenz zwischen Messung und 1-Schritt Physik-Praediktion.
% Residual targets: difference between measurement and 1-step physics prediction.
% Wird jeweils fuer STM und DTM, jeweils raw und smo berechnet.
if run_Hybrid && run_STM
    fprintf('  Berechne STM-Residuals...\n');
    Yp_stm = onestep_phys(@stm_step_v6, par, D_tr, dt, N_tr);
    Yr_stm_raw = Yt_raw - Yp_stm;
    Yr_stm_smo = Yt_smo - Yp_stm;
end
if run_Hybrid && run_DTM
    fprintf('  Berechne DTM-Residuals...\n');
    Yp_dtm = onestep_phys(@dtm_step_v6, par, D_tr, dt, N_tr);
    Yr_dtm_raw = Yt_raw - Yp_dtm;
    Yr_dtm_smo = Yt_smo - Yp_dtm;
end

% Architekturen sammeln / collect architectures
archs = {};
if use_GRU,  archs{end+1}='gru';  end
if use_NARX, archs{end+1}='narx'; end
if use_LSTM, archs{end+1}='lstm'; end

fprintf('  Architekturen: %s\n', strjoin(upper(archs), ', '));
fprintf('  Hidden: %d, Layers: %d, Epochs: %d\n\n', ai.hidden, ai.layers, ai.epochs);

% Training-Schleife / training loop
% Pro Architektur werden bis zu 6 Netze trainiert (AO/RS/RD x raw/smo).
% Per architecture, up to 6 networks are trained (AO/RS/RD x raw/smo).
nets = struct();
train_times = struct();

for iA = 1:numel(archs)
    a = archs{iA};

    % --- AI-only: lernt direkt den naechsten Zustand ---
    % --- AI-only: learns the next state directly ---
    if run_AIonly
        fprintf('  %s: AI-Only raw...', upper(a));
        tic;
        nets.([a '_ao_raw']) = train_net(a, Xf, Yt_raw, ai);
        train_times.([a '_ao_raw']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_ao_raw'])/60);

        fprintf('  %s: AI-Only smo...', upper(a));
        tic;
        nets.([a '_ao_smo']) = train_net(a, Xf, Yt_smo, ai);
        train_times.([a '_ao_smo']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_ao_smo'])/60);
    end

    % --- Hybrid STM: lernt das Residuum zur STM-Praediktion ---
    % --- Hybrid STM: learns the residual w.r.t. the STM prediction ---
    if run_Hybrid && run_STM
        fprintf('  %s: Res-STM raw...', upper(a));
        tic;
        nets.([a '_rs_raw']) = train_net(a, Xf, Yr_stm_raw, ai);
        train_times.([a '_rs_raw']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_rs_raw'])/60);

        fprintf('  %s: Res-STM smo...', upper(a));
        tic;
        nets.([a '_rs_smo']) = train_net(a, Xf, Yr_stm_smo, ai);
        train_times.([a '_rs_smo']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_rs_smo'])/60);
    end

    % --- Hybrid DTM: lernt das Residuum zur DTM-Praediktion ---
    % --- Hybrid DTM: learns the residual w.r.t. the DTM prediction ---
    if run_Hybrid && run_DTM
        fprintf('  %s: Res-DTM raw...', upper(a));
        tic;
        nets.([a '_rd_raw']) = train_net(a, Xf, Yr_dtm_raw, ai);
        train_times.([a '_rd_raw']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_rd_raw'])/60);

        fprintf('  %s: Res-DTM smo...', upper(a));
        tic;
        nets.([a '_rd_smo']) = train_net(a, Xf, Yr_dtm_smo, ai);
        train_times.([a '_rd_smo']) = toc;
        fprintf(' %.1f min\n', train_times.([a '_rd_smo'])/60);
    end
end

%% ================================================================
%  SPEICHERN / SAVE
%% ================================================================
ts_new = datestr(now,'yyyymmdd_HHMMSS');
save_file = fullfile(save_dir, ['Phase2_' ts_new '.mat']);

fprintf('\nSpeichere Phase 2 (Netze)...\n');
save(save_file, 'nets', 'archs', 'ai', 'train_times', ...
    'run_Hybrid', 'run_AIonly', 'run_STM', 'run_DTM', ...
    'use_GRU', 'use_NARX', 'use_LSTM', '-v7.3');

total_train_time = sum(struct2array(train_times));
fprintf('\n=== PHASE 2 FERTIG ===\n');
fprintf('Gespeichert: %s\n', save_file);
fprintf('Dateigroesse: %.1f MB\n', dir(save_file).bytes / 1e6);
fprintf('Gesamte Trainingszeit: %.1f h\n', total_train_time / 3600);
fprintf('\nWeiter mit: V6_Phase3_AIRollouts.m\n');

%% ================================================================
%  HILFSFUNKTIONEN / HELPER FUNCTIONS
%% ================================================================

% --------------------------------------------------------------
% onestep_phys
% Berechnet 1-Schritt-Praediktionen des Physikmodells auf Trainingsdaten.
% Position/psi-Werte werden verworfen, nur (vx,vy,r) werden zurueckgegeben.
% Computes 1-step physics predictions over the training data; only the
% (vx,vy,r) triplet is kept (positional outputs are discarded).
% --------------------------------------------------------------
function Yp = onestep_phys(step_fn, par, D, dt, N)
    Yp = zeros(N-1, 3);
    for k = 1:(N-1)
        [vn,wn,rn] = step_fn(D.vx(k),D.vy(k),D.r(k), 0,0,0, D.delta(k), par, dt);
        Yp(k,:) = [vn, wn, rn];
    end
end

% --------------------------------------------------------------
% train_net
% Baut + trainiert ein Sequence-to-Sequence-Netz fuer die gewaehlte
% Architektur. Eingabe/Ausgabe werden z-standardisiert; Mittelwerte
% und Standardabweichungen werden ins Modell-Struct zurueckgeschrieben,
% damit die Rollout-Phase identisch skalieren kann.
% Builds + trains a sequence-to-sequence network for the chosen
% architecture. Inputs and outputs are z-scored; means/stds are returned
% in the model struct so the rollout phase can apply the same scaling.
%
% NARX wird hier als kausales 1-D-ConvNet implementiert.
% NARX is implemented here as a causal 1-D convolutional network.
% --------------------------------------------------------------
function mdl = train_net(arch, X, Y, ai)
    nF = size(X,2);  nO = size(Y,2);
    % z-Standardisierung der Daten / z-score normalization
    mdl.muX = mean(X); mdl.sigX = std(X); mdl.sigX(mdl.sigX<1e-8)=1;
    mdl.muY = mean(Y); mdl.sigY = std(Y); mdl.sigY(mdl.sigY<1e-8)=1;
    Xn = (X - mdl.muX) ./ mdl.sigX;
    Yn = (Y - mdl.muY) ./ mdl.sigY;
    % Ganze Trainingsreihe als EINE Sequenz fuer die Deep-Learning-Toolbox
    % The entire training run is fed as ONE sequence to the DL toolbox
    XSeq = {Xn'};  YSeq = {Yn'};

    h = ai.hidden;
    nLayers = 2;   if isfield(ai,'layers'),  nLayers = ai.layers;  end
    dout    = 0.2; if isfield(ai,'dropout'), dout    = ai.dropout; end
    lrDrop  = 10;  if isfield(ai,'lr_drop'), lrDrop  = ai.lr_drop; end

    % Layer-Stack je Architektur aufbauen
    % Build layer stack depending on architecture
    switch lower(arch)
        case 'gru'
            L = sequenceInputLayer(nF, 'Name', 'input');
            for iL = 1:nLayers
                L = [L; gruLayer(h, 'OutputMode', 'sequence', 'Name', sprintf('gru%d',iL))];
                if dout > 0 && iL < nLayers
                    L = [L; dropoutLayer(dout, 'Name', sprintf('drop%d',iL))];
                end
            end
            L = [L; fullyConnectedLayer(nO, 'Name', 'fc'); regressionLayer('Name', 'out')];
        case 'lstm'
            L = sequenceInputLayer(nF, 'Name', 'input');
            for iL = 1:nLayers
                L = [L; lstmLayer(h, 'OutputMode', 'sequence', 'Name', sprintf('lstm%d',iL))]; 
                if dout > 0 && iL < nLayers
                    L = [L; dropoutLayer(dout, 'Name', sprintf('drop%d',iL))];
                end
            end
            L = [L; fullyConnectedLayer(nO, 'Name', 'fc'); regressionLayer('Name', 'out')];
        case 'narx'
            % NARX ~ causal 1-D ConvNet: Filtergroesse sinkt mit jeder Schicht.
            % NARX ~ causal 1-D ConvNet: kernel size decreases per layer.
            L = sequenceInputLayer(nF, 'Name', 'input');
            for iL = 1:nLayers
                ks = 5 - 2*(iL-1); ks = max(ks, 3);
                L = [L; convolution1dLayer(ks, h, 'Padding', 'causal', 'Name', sprintf('conv%d',iL))]; 
                L = [L; reluLayer('Name', sprintf('relu%d',iL))]; 
                if dout > 0 && iL < nLayers
                    L = [L; dropoutLayer(dout, 'Name', sprintf('drop%d',iL))]; 
                end
            end
            L = [L; fullyConnectedLayer(nO, 'Name', 'fc'); regressionLayer('Name', 'out')];
    end

    % Trainingsoptionen: Adam, optional LR-Drop nach N Epochen
    % Training options: Adam, optional LR drop every N epochs
    if lrDrop > 0
        opts = trainingOptions('adam', 'MaxEpochs', ai.epochs, 'MiniBatchSize', 1, ...
            'InitialLearnRate', ai.lr, 'LearnRateSchedule', 'piecewise', ...
            'LearnRateDropPeriod', lrDrop, 'LearnRateDropFactor', 0.5, ...
            'Shuffle', 'every-epoch', 'Verbose', false);
    else
        opts = trainingOptions('adam', 'MaxEpochs', ai.epochs, 'MiniBatchSize', 1, ...
            'InitialLearnRate', ai.lr, 'Shuffle', 'every-epoch', 'Verbose', false);
    end
    mdl.net = trainNetwork(XSeq, YSeq, L, opts);
    mdl.arch = arch;
end

% --------------------------------------------------------------
% Physikmodelle (identisch zu Phase 1) — benoetigt zur Residuum-Berechnung.
% Physics models (identical to phase 1) — needed to compute the residuals.
% Siehe Phase 1 fuer ausfuehrliche Beschreibung.
% See phase 1 for detailed documentation.
% --------------------------------------------------------------
function [vx_n,vy_n,r_n,psi_n,x_n,y_n,ax_n,ay_n,r_dot_n] = stm_step_v6(vx_s,vy_s,r_s,psi_s,x_s,y_s,dsw,p,dt)
    u = max(abs(vx_s), 0.5);
    beta_s = atan2(vy_s, u);
    delta_S = dsw / p.i_LV;
    delta_H = dsw / p.i_LH;
    alpha_V = delta_S - beta_s - (p.lV / u) * r_s;
    alpha_H = delta_H - beta_s + (p.lH / u) * r_s;
    FyV = p.Fy_max_V * tanh(p.c_aV * alpha_V / p.Fy_max_V);
    FyH = p.Fy_max_H * tanh(p.c_aH * alpha_H / p.Fy_max_H);
    beta_dot = (FyV + FyH) / (p.m * u) - r_s;
    r_dot = (p.lV * FyV - p.lH * FyH) / p.Jz;
    ax_n = 0; vx_n = vx_s;
    beta_n = beta_s + dt * beta_dot;
    r_n    = r_s    + dt * r_dot;
    vy_n   = vx_n * tan(beta_n);
    ay_n = (FyV + FyH) / p.m;
    r_dot_n = r_dot;
    psi_n = psi_s + dt * r_s;
    x_n   = x_s + dt*(vx_n*cos(psi_s) - vy_n*sin(psi_s));
    y_n   = y_s + dt*(vx_n*sin(psi_s) + vy_n*cos(psi_s));
end

function [vx_n,vy_n,r_n,psi_n,x_n,y_n,ax_n,ay_n,r_dot_n] = dtm_step_v6(vx_s,vy_s,r_s,psi_s,x_s,y_s,dsw,p,dt)
    delta_V = +dsw / p.i_LV;
    delta_H = +dsw / p.i_LH;
    d  = [delta_V, delta_V, delta_H, delta_H];
    rx = [+p.lV, +p.lV, -p.lH, -p.lH];
    ry = [-p.sV/2, +p.sV/2, -p.sH/2, +p.sH/2];
    Ca = [p.c_aV/2, p.c_aV/2, p.c_aH/2, p.c_aH/2];
    Fz = [p.Fz_1, p.Fz_2, p.Fz_3, p.Fz_4];
    v_cg = [vx_s; vy_s];
    Fx_sum = 0; Fy_sum = 0; Mz = 0;
    for w = 1:4
        vw = v_cg + r_s * [-ry(w); rx(w)];
        de = atan2(vw(2), max(vw(1), 0.1));
        alpha_w = d(w) - de;
        Fy_max_w = p.mu * Fz(w);
        Fy_w = Fy_max_w * tanh(Ca(w) * alpha_w / Fy_max_w);
        Fx_fzg = -Fy_w * sin(d(w));
        Fy_fzg =  Fy_w * cos(d(w));
        Fx_sum = Fx_sum + Fx_fzg;
        Fy_sum = Fy_sum + Fy_fzg;
        Mz     = Mz + rx(w)*Fy_fzg - ry(w)*Fx_fzg;
    end
    ay_n = Fy_sum / p.m;
    vy_dot = Fy_sum/p.m - vx_s*r_s;
    r_dot = Mz / p.Jz;
    ax_n = 0; r_dot_n = r_dot;
    vx_n  = vx_s + dt*ax_n;
    vy_n  = vy_s + dt*vy_dot;
    r_n   = r_s  + dt*r_dot;
    psi_n = psi_s + dt*r_s;
    x_n   = x_s + dt*(vx_n*cos(psi_s) - vy_n*sin(psi_s));
    y_n   = y_s + dt*(vx_n*sin(psi_s) + vy_n*cos(psi_s));
end
