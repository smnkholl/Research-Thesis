%% ============================================================
%  V1_Phase1_DataPhysics.m
%  Phase 1: Daten laden + Physik-Rollouts (STM, DTM)
%  Phase 1: Data loading + physics-based rollouts (STM, DTM)
%
%  Speichert / Saves: Phase1_<timestamp>.mat
%
%  WICHTIG: ds_factor hier anpassen fuer gewuenschte Abtastrate!
%  NOTE:    Adjust ds_factor below to choose the sampling rate:
%           ds_factor = 4  -> 256 Hz
%           ds_factor = 8  -> 128 Hz
%           ds_factor = 16 -> 64  Hz
%           ds_factor = 32 -> 32  Hz
%
%  Ablauf / Workflow:
%    1) Excel-Messdaten (Run0=Train, Run1=Val, Run2=Eval) laden und downsamplen.
%       Load Excel measurement data (Run0=train, Run1=val, Run2=eval) and downsample.
%    2) Messwert-Rekonstruktion: psi durch Integration von r, (x,y) durch
%       Integration von (vx,vy,psi). Basis fuer alle Fehlermetriken.
%       Reconstruct reference states: psi from r, (x,y) from (vx,vy,psi).
%    3) Physik-Rollouts (Single-Track STM + Double-Track DTM) ueber
%       vollen Praediktionshorizont mit tanh-Reifenmodell.
%       Physics rollouts (single-track STM + double-track DTM) over the
%       full prediction horizon using a tanh tyre model.
%% ============================================================
clear; clc; close all;

fprintf('=== PHASE 1: Daten + Physik-Rollouts ===\n');
fprintf('Startzeit: %s\n\n', datestr(now));

%% ================================================================
%  KONFIG (wird in Phase1.mat gespeichert fuer alle Phasen)
%  CONFIG (stored in Phase1.mat; consumed by all later phases)
%% ================================================================

% --- Pfade / Paths ---
project_root = "your_rrot";
data_root    = fullfile(project_root, "01_Data");
dataset      = "your_dataset";

% Drei Excel-Runs: Training, Validierung, Evaluation
% Three Excel runs: training, validation, evaluation
train_file   = "Data_Run0.xlsx";
val_file     = "Data_Run1.xlsx";
eval_file    = "Data_Run2.xlsx";

save_dir     = fullfile(project_root, "03_Results");
if ~exist(save_dir,'dir'); mkdir(save_dir); end

% --- Excel-Spaltennamen / Excel column headers ---
% Namen entsprechen den Kanalbezeichnungen des Rollenpruefstands.
% Names correspond to the roller dynamometer channel labels.
col.vx       = "SI Road Load Longitudinal Velocity";
col.vy       = "SI Road Load Lateral Velocity";
col.r        = "SI Road Load Yaw Velocity";
col.delta    = "Drive Robot AP Steer Feedback";
col.ax       = "CGR CG X Accel";
col.ay       = "CGR CG Y Accel";
col.Mz       = "CGR Yaw Moment";
col.r_dot    = "CGR Yaw Accel";
col.Fx       = "CGR X Force";
col.Fy       = "CGR Y Force";
col.whl_FL   = "SI FR_Radgeschw_VL";
col.whl_FR   = "SI FR_Radgeschw_VR";
col.whl_RL   = "SI FR_Radgeschw_HL";
col.whl_RR   = "SI FR_Radgeschw_HR";

% --- Abtastung / Sampling ---
% Rohdaten kommen mit 1024 Hz. Downsampling-Faktor bestimmt die spaetere
% Abtastrate aller Phasen (Training UND Auswertung).
% Raw data is sampled at 1024 Hz. The downsampling factor sets the effective
% sampling rate used throughout all phases (training AND evaluation).
fs_raw    = 1024;
ds_factor = 8;              % 4 -> 256 Hz, 8 -> 128 Hz, 16 -> 64 Hz, 32 -> 32 Hz
dt        = ds_factor / fs_raw;
fs        = 1 / dt;

fprintf('Abtastrate: %d Hz (ds_factor = %d)\n', round(fs), ds_factor);

% --- Performance-Optionen / Performance options ---
rollout_skip  = 1;      % Nur jeden n-ten Startpunkt (1=alle) / use every n-th start index
batch_size    = 256;    % Parallele Startpunkte pro Batch / parallel start indices per batch

% --- Praediktionshorizont / Prediction horizon ---
% horizon_s = 2 s. Zusaetzliche Checkpoints zur feineren Auswertung.
% horizon_s = 2 s. Additional checkpoints allow fine-grained evaluation.
horizon_s      = 2.0;
checkpoint_s   = [0.1, 0.5, 1.0, 1.5, 2.0];
checkpoint_idx = unique(max(2, round(checkpoint_s ./ dt) + 1), 'stable');
horizon        = checkpoint_idx(end);

fprintf('Praediktionshorizont: %.1f s (%d Schritte)\n', horizon_s, horizon);

% --- Fahrzeugparameter / Vehicle parameters ---
% m, Jz : Masse + Gier-Traegheit / mass + yaw inertia
% lV, lH: Abstand Schwerpunkt zu VA/HA / CG distance to front/rear axle
% sV, sH: Spurweite vorne/hinten / track width front/rear
% c_aV/H: Achsseitige Schraeglaufsteifigkeit (je Achse, NICHT je Rad!)
% c_aV/H: per-axle cornering stiffness (NOT per wheel — halved later in DTM)
% i_LV   : Lenkuebersetzung vorne / front steering ratio
% i_LH   : "Lenkuebersetzung" hinten (sehr gross => praktisch starr)
%          rear "steering ratio" (very large => essentially rigid)

% eigene Parameter ausfüllen / fill with your parameters
par.m    = 1;
par.Jz   = 1;
par.lV   = 1;
par.lH   = 1;
par.sV   = 1;
par.sH   = 1;
par.c_aV = 1;
par.c_aH = 1;
par.i_LV = 1;
par.i_LH = 1;
par.g    = 1;
par.mu   = 1;

% Statische Radlastverteilung nach Hebelarmen.
% Static wheel load distribution based on lever arms.
L = par.lV + par.lH;
par.Fz_V = par.m * par.g * par.lH / L;
par.Fz_H = par.m * par.g * par.lV / L;
par.Fy_max_V = par.mu * par.Fz_V;
par.Fy_max_H = par.mu * par.Fz_H;
% Pro-Rad-Lasten fuer DTM (4-Rad-Modell)
% Per-wheel loads for the DTM (4-wheel model)
par.Fz_1 = par.Fz_V / 2;
par.Fz_2 = par.Fz_V / 2;
par.Fz_3 = par.Fz_H / 2;
par.Fz_4 = par.Fz_H / 2;

% Unterhalb vx_min wird der Rollout abgebrochen (Singularitaeten bei v->0).
% Below vx_min rollouts are aborted (avoids singularities at v->0).
vx_min = 2.0;

% --- KI-Hyperparameter (werden an Phase 2 weitergegeben) ---
% --- NN hyperparameters (forwarded to phase 2) ---
ai.hidden    = 128;
ai.layers    = 2;
ai.dropout   = 0.2;
ai.epochs    = 40;
ai.lr        = 1e-3;
ai.lr_drop   = 10;
ai.smooth_w  = 51;     % Glaettungsfenster fuer "smo"-Targets / smoothing window for "smo" targets
ai.alpha     = 0.10;   % Daempfung der Residualkorrektur / damping of the residual correction
ai.clip_vx   = 0.20;   % Clipping-Grenzen fuer das Residuum / clipping bounds on the residual
ai.clip_vy   = 0.20;
ai.clip_r    = 0.10;

% --- Modellauswahl (werden an Phase 2/3 weitergegeben) ---
% --- Model selection (forwarded to phases 2 and 3) ---
run_STM    = true;
run_DTM    = true;
run_Hybrid = true;
run_AIonly = true;
use_GRU    = true;
use_NARX   = true;
use_LSTM   = true;

%% ================================================================
%  1) DATEN LADEN / LOAD DATA
%% ================================================================
data_dir = fullfile(data_root, dataset);
fprintf('\n[1/2] Lade Daten...\n');

% Evaluationslauf (Run2) und Trainingslauf (Run0) werden geladen.
% Eval run (Run2) and training run (Run0) are loaded.
D      = load_all_columns(fullfile(data_dir, eval_file),  col, ds_factor);
D_tr   = load_all_columns(fullfile(data_dir, train_file), col, ds_factor);
N      = D.N;   N_tr = D_tr.N;
fprintf('  Eval:  %d Samples @ %d Hz (%.1f s)\n', N, round(fs), N*dt);
fprintf('  Train: %d Samples @ %d Hz (%.1f s)\n', N_tr, round(fs), N_tr*dt);

% Messwert-Rekonstruktion: psi aus r integrieren, (x,y) aus (vx,vy,psi).
% Reconstruct reference states: integrate psi from r, (x,y) from (vx,vy,psi).
t_vec    = (0:N-1)' * dt;
D.psi    = cumtrapz(t_vec, D.r);
[D.x, D.y] = integrate_pos(D.vx, D.vy, D.psi, dt, N);
D.omega_dot = [diff(D.r)/dt; 0];
D.a_x       = zeros(N,1);
D.a_y       = D.vx .* D.r;

% Performance-Info
n_starts_total = N - horizon - 1;
n_starts_used  = length(1:rollout_skip:n_starts_total);
fprintf('  Rollout: %d/%d Startpunkte (skip=%d)\n', n_starts_used, n_starts_total, rollout_skip);

%% ================================================================
%  2) PHYSIK-ROLLOUTS / PHYSICS ROLLOUTS
%% ================================================================
% Beide Modelle laufen autoregressiv ueber den gesamten Horizont.
% Both models are rolled out autoregressively over the full horizon.
fprintf('\n[2/2] Physik-Rollouts (V6: tanh-Reifen)...\n');

if run_STM
    fprintf('  STM...\n');
    tic;
    [R_STM, T_STM] = physics_rollout(@stm_step_v6, par, D, dt, N, horizon, vx_min, rollout_skip);
    fprintf('    -> %.1f s\n', toc);
end

if run_DTM
    fprintf('  DTM...\n');
    tic;
    [R_DTM, T_DTM] = physics_rollout(@dtm_step_v6, par, D, dt, N, horizon, vx_min, rollout_skip);
    fprintf('    -> %.1f s\n', toc);
end

%% ================================================================
%  SPEICHERN / SAVE
%% ================================================================
ts = datestr(now,'yyyymmdd_HHMMSS');
save_file = fullfile(save_dir, ['Phase1_' ts '.mat']);

fprintf('\nSpeichere Phase 1...\n');
save(save_file, ...
    'D', 'D_tr', 'par', 'ai', 'col', ...
    'dt', 'fs', 'N', 'N_tr', 'horizon', 'horizon_s', ...
    'checkpoint_s', 'checkpoint_idx', ...
    'rollout_skip', 'batch_size', 'vx_min', ...
    'run_STM', 'run_DTM', 'run_Hybrid', 'run_AIonly', ...
    'use_GRU', 'use_NARX', 'use_LSTM', ...
    'R_STM', 'T_STM', 'R_DTM', 'T_DTM', ...
    't_vec', 'save_dir', 'ts', ...
    '-v7.3');

fprintf('\n=== PHASE 1 FERTIG ===\n');
fprintf('Gespeichert: %s\n', save_file);
fprintf('Dateigroesse: %.1f MB\n', dir(save_file).bytes / 1e6);
fprintf('\nWeiter mit: V6_Phase2_Training.m\n');

%% ================================================================
%  HILFSFUNKTIONEN / HELPER FUNCTIONS
%% ================================================================

% --------------------------------------------------------------
% load_all_columns
% Laedt eine Excel-Datei und downsampelt alle benoetigten Spalten.
% Loads one Excel file and downsamples all required columns.
% Erkennt automatisch, ob delta/r in Grad vorliegen und konvertiert
% in Radiant (99%-Perzentil-Heuristik).
% Auto-detects whether delta/r are in degrees and converts to radians
% using a 99th-percentile heuristic.
% --------------------------------------------------------------
function D = load_all_columns(filepath, col, dsf)
    T = readtable(filepath);
    hdr = T.Properties.VariableDescriptions;
    if isempty(hdr), hdr = T.Properties.VariableNames; end
    p = @(name) downsample_col(T, hdr, name, dsf);
    % Pflichtspalten / mandatory columns
    D.vx    = p(col.vx);
    D.vy    = p(col.vy);
    D.r     = p(col.r);
    D.delta = p(col.delta);
    % Optionale Spalten (fehlen tolerant) / optional columns (missing tolerated)
    D.ax_cgr  = p_safe(T, hdr, col.ax, dsf);
    D.ay_cgr  = p_safe(T, hdr, col.ay, dsf);
    D.Mz      = p_safe(T, hdr, col.Mz, dsf);
    D.r_dot   = p_safe(T, hdr, col.r_dot, dsf);
    D.whl_FL  = p_safe(T, hdr, col.whl_FL, dsf);
    D.whl_FR  = p_safe(T, hdr, col.whl_FR, dsf);
    D.whl_RL  = p_safe(T, hdr, col.whl_RL, dsf);
    D.whl_RR  = p_safe(T, hdr, col.whl_RR, dsf);
    D.N = length(D.vx);
    % Heuristik: grosse Werte => Einheit ist vermutlich Grad => umrechnen
    % Heuristic: large magnitudes => likely degrees => convert to rad
    if prctile(abs(D.delta),99) > 0.5, D.delta = deg2rad(D.delta); end
    if prctile(abs(D.r),99) > 2, D.r = deg2rad(D.r); end
end

% --------------------------------------------------------------
% downsample_col: Spalte auslesen, Komma->Punkt, dann jeden dsf-ten Wert.
% downsample_col: read column, convert comma decimals, take every dsf-th sample.
% --------------------------------------------------------------
function v = downsample_col(T, hdr, name, dsf)
    ix = find(strcmp(hdr, name));
    if isempty(ix), error("Spalte '%s' nicht gefunden.", name); end
    raw = str2double(strrep(string(T{2:end, ix}), ",", "."));
    v = raw(1:dsf:end);
end

% --------------------------------------------------------------
% p_safe: Wie downsample_col, aber liefert NaN-Vektor falls Spalte fehlt.
% p_safe: Same as downsample_col but returns NaNs if column is missing.
% --------------------------------------------------------------
function v = p_safe(T, hdr, name, dsf)
    ix = find(strcmp(hdr, name));
    if isempty(ix)
        n = floor((height(T)-1) / dsf);
        v = nan(n, 1);
        return;
    end
    raw = str2double(strrep(string(T{2:end, ix}), ",", "."));
    v = raw(1:dsf:end);
end

% --------------------------------------------------------------
% integrate_pos: Euler-Integration der CG-Position im Welt-KOS.
% integrate_pos: Euler integration of CG position in world frame.
% --------------------------------------------------------------
function [x,y] = integrate_pos(vx, vy, psi, dt, N)
    x = zeros(N,1); y = zeros(N,1);
    for k = 2:N
        x(k) = x(k-1) + dt*(vx(k-1)*cos(psi(k-1)) - vy(k-1)*sin(psi(k-1)));
        y(k) = y(k-1) + dt*(vx(k-1)*sin(psi(k-1)) + vy(k-1)*cos(psi(k-1)));
    end
end

% --------------------------------------------------------------
% physics_rollout
% Autoregressiver Rollout fuer ein physikalisches Modell ab jedem
% gueltigen Startindex. Liefert Praediktionsmatrizen [N x H] und
% Timing pro Startpunkt.
% Autoregressive rollout of a physics model from every valid start
% index. Returns prediction matrices [N x H] and per-start timing.
% --------------------------------------------------------------
function [R, T] = physics_rollout(step_fn, par, D, dt, N, H, vxmin, skip)
    fn = ["vx","vy","r","psi","x","y","ax","ay","r_dot"];
    for f = fn; R.(f) = nan(N, H); end
    T.per_start_s = zeros(N, 1);
    for k = 1:skip:(N-H-1)
        if D.vx(k) < vxmin, continue; end
        tStart = tic;
        % Initialzustand aus Messung / initial state from measurement
        vs=D.vx(k); ws=D.vy(k); rs=D.r(k);
        ps=D.psi(k); xs=D.x(k); ys=D.y(k);
        for i = 1:H
            if vs < vxmin, break; end
            % Ein Zeitschritt des Modells / single model step
            [vs,ws,rs,ps,xs,ys,axs,ays,rds] = step_fn(vs,ws,rs,ps,xs,ys,D.delta(k+i-1),par,dt);
            R.vx(k,i)=vs; R.vy(k,i)=ws; R.r(k,i)=rs;
            R.psi(k,i)=ps; R.x(k,i)=xs; R.y(k,i)=ys;
            R.ax(k,i)=axs; R.ay(k,i)=ays; R.r_dot(k,i)=rds;
        end
        T.per_start_s(k) = toc(tStart);
    end
    valid = T.per_start_s > 0;
    T.summary.min_s = min(T.per_start_s(valid));
    T.summary.avg_s = mean(T.per_start_s(valid));
    T.summary.max_s = max(T.per_start_s(valid));
end

% --------------------------------------------------------------
% stm_step_v6: Ein Zeitschritt Single-Track-Modell (linearer Einspurer)
% mit tanh-Reifen (saturierende Seitenkraft) und Schwimmwinkel beta.
% stm_step_v6: One time step of the single-track (bicycle) model with
% tanh tyre model (saturating lateral force) and side-slip angle beta.
%
% Konventionen / conventions:
%   delta_S = +dsw/i_LV  (Lenkradwinkel -> Radwinkel vorne)
%   delta_H = +dsw/i_LH  (Hinterachse quasi starr wegen grosser Uebersetzung)
%   vx wird hier als konstant angenommen (ax = 0): reiner Lateraldynamik-Step.
%   vx is held constant here (ax = 0): this is a pure lateral-dynamics step.
% --------------------------------------------------------------
function [vx_n,vy_n,r_n,psi_n,x_n,y_n,ax_n,ay_n,r_dot_n] = stm_step_v6(vx_s,vy_s,r_s,psi_s,x_s,y_s,dsw,p,dt)
    % Laengsgeschwindigkeits-Floor gegen Singularitaet bei v->0
    % Longitudinal-speed floor to avoid singularities near v->0
    u = max(abs(vx_s), 0.5);
    beta_s = atan2(vy_s, u);
    delta_S = dsw / p.i_LV;
    delta_H = dsw / p.i_LH;
    % Achsseitige Schraeglaufwinkel / axle slip angles
    alpha_V = delta_S - beta_s - (p.lV / u) * r_s;
    alpha_H = delta_H - beta_s + (p.lH / u) * r_s;
    % Saturierte Seitenkraefte (Mu-Kreis via tanh) / saturated lateral forces via tanh
    FyV = p.Fy_max_V * tanh(p.c_aV * alpha_V / p.Fy_max_V);
    FyH = p.Fy_max_H * tanh(p.c_aH * alpha_H / p.Fy_max_H);
    % Schwimmwinkel- und Gier-Dynamik / side-slip and yaw dynamics
    beta_dot = (FyV + FyH) / (p.m * u) - r_s;
    r_dot = (p.lV * FyV - p.lH * FyH) / p.Jz;
    ax_n = 0;
    vx_n = vx_s;
    % Euler-Fortschreibung / Euler update
    beta_n = beta_s + dt * beta_dot;
    r_n    = r_s    + dt * r_dot;
    vy_n   = vx_n * tan(beta_n);
    ay_n = (FyV + FyH) / p.m;
    r_dot_n = r_dot;
    % Positionen im Welt-KOS / world-frame pose
    psi_n = psi_s + dt * r_s;
    x_n   = x_s + dt*(vx_n*cos(psi_s) - vy_n*sin(psi_s));
    y_n   = y_s + dt*(vx_n*sin(psi_s) + vy_n*cos(psi_s));
end

% --------------------------------------------------------------
% dtm_step_v6: Ein Zeitschritt Zweispurmodell (Double-Track, 4 Raeder)
% mit tanh-Reifen pro Rad. Laengsdynamik ist bewusst entkoppelt (ax=0).
% dtm_step_v6: One time step of the double-track (4-wheel) model with a
% per-wheel tanh tyre. Longitudinal dynamics are intentionally decoupled (ax=0).
%
% Wichtig: Per-Rad-Steifigkeiten = c_aV/2 bzw. c_aH/2 (je Achse durch 2).
% Important: per-wheel cornering stiffness is c_aV/2, c_aH/2 (axle value halved).
% Vorzeichen bewusst +dsw/i_LV (abweichend vom STM, siehe Konvention im Text).
% Sign convention is intentionally +dsw/i_LV here (differs from STM, see thesis).
% --------------------------------------------------------------
function [vx_n,vy_n,r_n,psi_n,x_n,y_n,ax_n,ay_n,r_dot_n] = dtm_step_v6(vx_s,vy_s,r_s,psi_s,x_s,y_s,dsw,p,dt)
    delta_V = +dsw / p.i_LV;
    delta_H = +dsw / p.i_LH;
    % Rad 1..4: FL, FR, RL, RR (Reihenfolge konsistent mit Fz_1..Fz_4)
    % Wheel 1..4: FL, FR, RL, RR (order consistent with Fz_1..Fz_4)
    d  = [delta_V, delta_V, delta_H, delta_H];
    rx = [+p.lV, +p.lV, -p.lH, -p.lH];
    ry = [-p.sV/2, +p.sV/2, -p.sH/2, +p.sH/2];
    Ca = [p.c_aV/2, p.c_aV/2, p.c_aH/2, p.c_aH/2];
    Fz = [p.Fz_1, p.Fz_2, p.Fz_3, p.Fz_4];
    v_cg = [vx_s; vy_s];
    Fx_sum = 0; Fy_sum = 0; Mz = 0;
    for w = 1:4
        % Geschwindigkeit am Radaufstandspunkt / velocity at the wheel contact point
        vw = v_cg + r_s * [-ry(w); rx(w)];
        de = atan2(vw(2), max(vw(1), 0.1));
        alpha_w = d(w) - de;
        Fy_max_w = p.mu * Fz(w);
        Fy_w = Fy_max_w * tanh(Ca(w) * alpha_w / Fy_max_w);
        % Rotation der Radkraft in das Fahrzeug-KOS / rotate wheel force into vehicle frame
        Fx_fzg = -Fy_w * sin(d(w));
        Fy_fzg =  Fy_w * cos(d(w));
        Fx_sum = Fx_sum + Fx_fzg;
        Fy_sum = Fy_sum + Fy_fzg;
        Mz     = Mz + rx(w)*Fy_fzg - ry(w)*Fx_fzg;
    end
    ay_n = Fy_sum / p.m;
    % Lateralgleichung mit Zentrifugalterm / lateral eq. with centripetal term
    vy_dot = Fy_sum/p.m - vx_s*r_s;
    r_dot = Mz / p.Jz;
    ax_n = 0;
    r_dot_n = r_dot;
    % Euler-Fortschreibung der Zustaende / Euler state update
    vx_n  = vx_s + dt*ax_n;
    vy_n  = vy_s + dt*vy_dot;
    r_n   = r_s  + dt*r_dot;
    psi_n = psi_s + dt*r_s;
    x_n   = x_s + dt*(vx_n*cos(psi_s) - vy_n*sin(psi_s));
    y_n   = y_s + dt*(vx_n*sin(psi_s) + vy_n*cos(psi_s));
end
