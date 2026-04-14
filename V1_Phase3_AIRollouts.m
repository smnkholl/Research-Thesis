%% ============================================================
%  V1_Phase3_AIRollouts.m
%  Phase 3: KI-Rollouts (MODELLWEISE, RAM-optimiert, Resume-faehig)
%  Phase 3: Neural-network rollouts (per-model, memory-friendly, resumable)
%
%  Laedt     / Loads:  Phase1_*.mat, Phase2_*.mat (je neueste / newest)
%  Speichert / Saves:  Phase3_<modellname>.mat  (je Modell separat! / one per model)
%
%  FEATURES:
%  - Jedes Modell wird einzeln verarbeitet und sofort gespeichert.
%    Each model is processed and saved individually.
%  - RAM wird nach jedem Modell freigegeben ("clear R T").
%    Memory is released after every model.
%  - Bereits fertige Modelle werden uebersprungen (Resume-Fall).
%    Models that are already present on disk are skipped (resume).
%  - Falls MATLAB abstuerzt: einfach Skript erneut starten.
%    If MATLAB crashes, simply re-run the script.
%
%  Rollout-Logik / rollout logic:
%    - AI-only : Netz liefert direkt den naechsten (vx,vy,r); (psi,x,y) werden
%                mit der gleichen harten Kinematik integriert wie bei der Physik.
%                The network directly outputs the next (vx,vy,r); (psi,x,y) are
%                integrated with the same hard-coded kinematics as the physics.
%    - Hybrid  : Physik-Step erzeugt (vx,vy,r,psi,x,y); das Netz liefert ein
%                Residuum, das nur auf (vx,vy,r) addiert wird (geklippt + gedaempft).
%                (psi,x,y) werden aus der Physik uebernommen (NICHT neu integriert).
%                Physics step yields the full (vx,vy,r,psi,x,y); the network
%                produces a residual that is applied ONLY to (vx,vy,r) after
%                clipping and alpha-damping. (psi,x,y) are taken from physics
%                directly (not re-integrated from the corrected velocities).
%% ============================================================
clear; clc; close all;

fprintf('=== PHASE 3: KI-Rollouts (RAM-optimiert) ===\n');
fprintf('Startzeit: %s\n\n', datestr(now));

%% ================================================================
%  LADEN / LOAD
%% ================================================================
project_root = "C:\Users\nikla\Documents\MATLAB\07_Forschungsarbeit_Ludmann_PoCV4c";
save_dir     = fullfile(project_root, "03_Results");

% Phase 1 laden / load Phase 1 (newest)
files1 = dir(fullfile(save_dir, 'Phase1_*.mat'));
if isempty(files1), error('Phase1_*.mat nicht gefunden!'); end
[~, idx] = max([files1.datenum]);
phase1_file = fullfile(save_dir, files1(idx).name);
fprintf('Lade Phase1: %s\n', phase1_file);
load(phase1_file, 'D', 'par', 'ai', 'dt', 'N', 'horizon', 'rollout_skip', 'batch_size', 'vx_min', ...
    'run_STM', 'run_DTM', 'run_Hybrid', 'run_AIonly');

% Phase 2 laden / load Phase 2 (newest)
files2 = dir(fullfile(save_dir, 'Phase2_*.mat'));
if isempty(files2), error('Phase2_*.mat nicht gefunden!'); end
[~, idx] = max([files2.datenum]);
phase2_file = fullfile(save_dir, files2(idx).name);
fprintf('Lade Phase2: %s\n', phase2_file);
load(phase2_file, 'nets', 'archs');

fprintf('\nKonfiguration:\n');
fprintf('  Abtastrate: dt = %.4f s\n', dt);
fprintf('  Horizont: %d Schritte\n', horizon);
fprintf('  Batch-Size: %d\n', batch_size);
fprintf('  Skip: %d\n\n', rollout_skip);

%% ================================================================
%  KI-ROLLOUTS (MODELLWEISE) / NN ROLLOUTS (PER MODEL)
%% ================================================================
fprintf('[1/1] KI-Rollouts (modellweise)...\n\n');

ts_phase3 = datestr(now,'yyyymmdd_HHMMSS');
completed_models = {};
skipped_models = {};
rollout_times = struct();

% Aussenschleife: Architekturen (GRU/LSTM/NARX)
% Outer loop: architectures (GRU/LSTM/NARX)
for iA = 1:numel(archs)
    a = archs{iA};

    % --- AIOnly: reines AI-Modell, raw + smo ---
    % --- AI-only: pure AI model, raw + smo ---
    if run_AIonly
        for v = ["raw", "smo"]
            key = [a '_ao_' char(v)];
            tag = ['AIOnly_' upper(a) '_' char(v)];

            % Resume: ist das Ergebnis schon vorhanden?
            % Resume: does the result file already exist?
            check_file = fullfile(save_dir, ['Phase3_' tag '.mat']);
            if exist(check_file, 'file')
                fprintf('  [SKIP] %s: bereits vorhanden.\n', tag);
                skipped_models{end+1} = tag; 
                continue;
            end

            fprintf('  [RUN]  %s...', tag);
            tic;
            mdl = nets.(key);
            [R, T] = aionly_rollout_batched(mdl, D, dt, N, horizon, vx_min, rollout_skip, batch_size);
            rollout_times.(tag) = toc;

            % Sofort speichern, danach RAM freigeben
            % Save immediately, then release memory
            save(fullfile(save_dir, ['Phase3_' tag '.mat']), 'R', 'T', 'tag', '-v7.3');
            fprintf(' %.1f min -> gespeichert.\n', rollout_times.(tag)/60);
            completed_models{end+1} = tag; 

            clear R T;
        end
    end

    % --- Hybrid STM: STM-Physik + gelerntes Residuum ---
    % --- Hybrid STM: STM physics + learned residual ---
    if run_Hybrid && run_STM
        for v = ["raw", "smo"]
            key = [a '_rs_' char(v)];
            tag = ['STM_' upper(a) '_' char(v)];

            check_file = fullfile(save_dir, ['Phase3_' tag '.mat']);
            if exist(check_file, 'file')
                fprintf('  [SKIP] %s: bereits vorhanden.\n', tag);
                skipped_models{end+1} = tag; 
                continue;
            end

            fprintf('  [RUN]  %s...', tag);
            tic;
            mdl = nets.(key);
            [R, T] = hybrid_rollout_batched(@stm_step_v6, par, mdl, ai, D, dt, N, horizon, vx_min, rollout_skip, batch_size);
            rollout_times.(tag) = toc;

            save(fullfile(save_dir, ['Phase3_' tag '.mat']), 'R', 'T', 'tag', '-v7.3');
            fprintf(' %.1f min -> gespeichert.\n', rollout_times.(tag)/60);
            completed_models{end+1} = tag;

            clear R T;
        end
    end

    % --- Hybrid DTM: DTM-Physik + gelerntes Residuum ---
    % --- Hybrid DTM: DTM physics + learned residual ---
    if run_Hybrid && run_DTM
        for v = ["raw", "smo"]
            key = [a '_rd_' char(v)];
            tag = ['DTM_' upper(a) '_' char(v)];

            check_file = fullfile(save_dir, ['Phase3_' tag '.mat']);
            if exist(check_file, 'file')
                fprintf('  [SKIP] %s: bereits vorhanden.\n', tag);
                skipped_models{end+1} = tag;
                continue;
            end

            fprintf('  [RUN]  %s...', tag);
            tic;
            mdl = nets.(key);
            [R, T] = hybrid_rollout_batched(@dtm_step_v6, par, mdl, ai, D, dt, N, horizon, vx_min, rollout_skip, batch_size);
            rollout_times.(tag) = toc;

            save(fullfile(save_dir, ['Phase3_' tag '.mat']), 'R', 'T', 'tag', '-v7.3');
            fprintf(' %.1f min -> gespeichert.\n', rollout_times.(tag)/60);
            completed_models{end+1} = tag;

            clear R T;
        end
    end
end

% Metadaten speichern / save metadata
save(fullfile(save_dir, ['Phase3_meta_' ts_phase3 '.mat']), ...
    'completed_models', 'skipped_models', 'rollout_times', 'ts_phase3');

fprintf('\n=== PHASE 3 FERTIG ===\n');
fprintf('Neu berechnet: %d\n', numel(completed_models));
fprintf('Uebersprungen: %d\n', numel(skipped_models));

if ~isempty(fieldnames(rollout_times))
    total_time = sum(struct2array(rollout_times));
    fprintf('Gesamte Rollout-Zeit: %.1f h\n', total_time / 3600);
end

fprintf('\nWeiter mit: V6_Phase4_Evaluation.m\n');

%% ================================================================
%  HILFSFUNKTIONEN / HELPER FUNCTIONS
%% ================================================================

% --------------------------------------------------------------
% aionly_rollout_batched
% Autoregressiver AI-only-Rollout ueber alle gueltigen Startpunkte,
% batchweise verarbeitet (B Startpunkte parallel im Netz).
% RNN-Architekturen (GRU/LSTM) nutzen predictAndUpdateState, um den
% internen Zustand ueber den Horizont mitzufuehren. Bei jedem Schritt
% wird der Lenkwinkel des Zeitpunkts k+i neu eingespeist.
% Autoregressive AI-only rollout over all valid start indices, processed
% in batches of size B. Recurrent architectures (GRU/LSTM) use
% predictAndUpdateState to carry their internal state across the horizon.
% The steering input at each step is re-fed from the measurement.
% --------------------------------------------------------------
function [R, T] = aionly_rollout_batched(mdl, D, dt, N, H, vxmin, skip, batchsz)
    fn = ["vx","vy","r","psi","x","y","ax","ay","r_dot"];
    for f = fn; R.(f) = nan(N,H); end
    T.per_start_s = zeros(N,1);
    is_rnn = any(strcmp(mdl.arch, {'gru','lstm'}));
    % Alle Startindizes filtern (vx >= vx_min)
    % Filter admissible start indices (vx >= vx_min)
    all_k = 1:skip:(N-H-1);
    valid_mask = D.vx(all_k) >= vxmin;
    valid_k = all_k(valid_mask);
    nK = numel(valid_k);
    if nK == 0, return; end

    % Schleife ueber Batches von Startpunkten
    % Loop over batches of start indices
    for bStart = 1:batchsz:nK
        bEnd = min(bStart + batchsz - 1, nK);
        k_batch = valid_k(bStart:bEnd);
        B = numel(k_batch);
        tStart = tic;
        % Initialzustaende aus der Messung
        % Initial states taken from measurement
        vs = D.vx(k_batch); ws = D.vy(k_batch); rs = D.r(k_batch);
        ps = D.psi(k_batch); xs = D.x(k_batch); ys = D.y(k_batch);
        % RNN-State pro Batch resetten
        % Reset RNN state at the start of each batch
        if is_rnn, net_b = resetState(mdl.net); else, net_b = mdl.net; end
        for i = 1:H
            ok = vs >= vxmin;
            if ~any(ok), break; end
            % Features: aktueller Zustand + Lenkwinkel bei k+i
            % Features: current state + steering input at k+i
            delta_i = D.delta(k_batch + i);
            feat = [vs, ws, rs, delta_i]';
            % z-Standardisierung (gleiche Skalen wie Training)
            % z-score with training-time stats
            feat = (feat - mdl.muX') ./ mdl.sigX';
            if is_rnn
                [net_b, pn] = predictAndUpdateState(net_b, feat);
            else
                pn = predict(net_b, feat);
            end
            % Rueckskalierung auf physikalische Einheiten
            % Rescale predictions back to physical units
            pr = double(pn)' .* mdl.sigY + mdl.muY;
            vs = pr(:,1); ws = pr(:,2); rs = pr(:,3);
            % Kinematische Integration (identisch zu Physik)
            % Kinematic integration (identical to the physics models)
            ps = ps + dt * rs;
            xs = xs + dt .* (vs .* cos(ps) - ws .* sin(ps));
            ys = ys + dt .* (vs .* sin(ps) + ws .* cos(ps));
            % Ergebnisse einschreiben, nur fuer noch gueltige Startpunkte
            % Write results; only for batch entries still above vx_min
            for j = 1:B
                if ok(j)
                    kj = k_batch(j);
                    R.vx(kj,i)=vs(j); R.vy(kj,i)=ws(j); R.r(kj,i)=rs(j);
                    R.psi(kj,i)=ps(j); R.x(kj,i)=xs(j); R.y(kj,i)=ys(j);
                    R.ax(kj,i)=0; R.ay(kj,i)=vs(j)*rs(j); R.r_dot(kj,i)=0;
                end
            end
        end
        % Batch-Timing auf einzelne Startpunkte verteilen
        % Distribute batch wall time across the batch members
        elapsed = toc(tStart);
        for j = 1:B, T.per_start_s(k_batch(j)) = elapsed / B; end
    end
    valid = T.per_start_s > 0;
    T.summary.min_s = min(T.per_start_s(valid));
    T.summary.avg_s = mean(T.per_start_s(valid));
    T.summary.max_s = max(T.per_start_s(valid));
end

% --------------------------------------------------------------
% hybrid_rollout_batched
% Autoregressiver Hybrid-Rollout. Pro Schritt:
%   1) Physik-Step liefert Kandidat (vx,vy,r,psi,x,y)
%   2) Netz liefert Residuum (vx,vy,r); geklippt mit ai.clip_* und
%      gedaempft mit ai.alpha.
%   3) Nur (vx,vy,r) werden korrigiert; (psi,x,y) werden aus der
%      Physik uebernommen (NICHT aus den korrigierten Geschwindigkeiten
%      neu integriert).
%   Autoregressive hybrid rollout. Per step:
%   1) Physics produces a candidate (vx,vy,r,psi,x,y).
%   2) Network produces a residual on (vx,vy,r), clipped by ai.clip_*
%      and damped by ai.alpha.
%   3) Only (vx,vy,r) are corrected; (psi,x,y) are taken directly from
%      the physics step and NOT re-integrated from the corrected velocities.
% --------------------------------------------------------------
function [R, T] = hybrid_rollout_batched(step_fn, par, mdl, ai, D, dt, N, H, vxmin, skip, batchsz)
    fn = ["vx","vy","r","psi","x","y","ax","ay","r_dot"];
    for f = fn; R.(f) = nan(N,H); end
    T.per_start_s = zeros(N,1);
    % Clip-Grenzen und Daempfung aus Hyperparametern
    % Clipping bounds and damping from hyperparameters
    cl = [ai.clip_vx, ai.clip_vy, ai.clip_r];
    alpha = ai.alpha;
    is_rnn = any(strcmp(mdl.arch, {'gru','lstm'}));
    all_k = 1:skip:(N-H-1);
    valid_mask = D.vx(all_k) >= vxmin;
    valid_k = all_k(valid_mask);
    nK = numel(valid_k);
    if nK == 0, return; end

    for bStart = 1:batchsz:nK
        bEnd = min(bStart + batchsz - 1, nK);
        k_batch = valid_k(bStart:bEnd);
        B = numel(k_batch);
        tStart = tic;
        vs = D.vx(k_batch); ws = D.vy(k_batch); rs = D.r(k_batch);
        ps = D.psi(k_batch); xs = D.x(k_batch); ys = D.y(k_batch);
        if is_rnn, net_b = resetState(mdl.net); else, net_b = mdl.net; end
        for i = 1:H
            ok = vs >= vxmin;
            if ~any(ok), break; end
            % (1) Physik-Step fuer jeden Batch-Eintrag (serielle Schleife
            %     weil die Physikfunktion skalarwertig ist).
            % (1) Physics step per batch entry (serial loop — the physics
            %     function is scalar-valued).
            vp = zeros(B,1); wp = zeros(B,1); rp = zeros(B,1);
            pp = zeros(B,1); xp = zeros(B,1); yp = zeros(B,1);
            axp = zeros(B,1); ayp = zeros(B,1); rdp = zeros(B,1);
            for j = 1:B
                if ok(j)
                    delta_j = D.delta(k_batch(j) + i - 1);
                    [vp(j),wp(j),rp(j),pp(j),xp(j),yp(j),axp(j),ayp(j),rdp(j)] = ...
                        step_fn(vs(j),ws(j),rs(j),ps(j),xs(j),ys(j), delta_j, par, dt);
                end
            end
            % (2) Netz-Forward fuer gesamten Batch, danach clippen und daempfen.
            % (2) Network forward pass over the whole batch; then clip + damp.
            delta_i = D.delta(k_batch + i - 1);
            feat = [vs, ws, rs, delta_i]';
            feat = (feat - mdl.muX') ./ mdl.sigX';
            if is_rnn
                [net_b, rn] = predictAndUpdateState(net_b, feat);
            else
                rn = predict(net_b, feat);
            end
            res = double(rn)' .* mdl.sigY + mdl.muY;
            res = max(min(res, cl), -cl) * alpha;
            % (3) Korrektur nur auf (vx,vy,r); (psi,x,y) direkt aus Physik.
            % (3) Correction applied only to (vx,vy,r); (psi,x,y) from physics.
            vs = vp + res(:,1); ws = wp + res(:,2); rs = rp + res(:,3);
            ps = pp; xs = xp; ys = yp;
            for j = 1:B
                if ok(j)
                    kj = k_batch(j);
                    R.vx(kj,i)=vs(j); R.vy(kj,i)=ws(j); R.r(kj,i)=rs(j);
                    R.psi(kj,i)=ps(j); R.x(kj,i)=xs(j); R.y(kj,i)=ys(j);
                    R.ax(kj,i)=axp(j); R.ay(kj,i)=ayp(j); R.r_dot(kj,i)=rdp(j);
                end
            end
        end
        elapsed = toc(tStart);
        for j = 1:B, T.per_start_s(k_batch(j)) = elapsed / B; end
    end
    valid = T.per_start_s > 0;
    T.summary.min_s = min(T.per_start_s(valid));
    T.summary.avg_s = mean(T.per_start_s(valid));
    T.summary.max_s = max(T.per_start_s(valid));
end

% --------------------------------------------------------------
% Physikmodelle (identisch zu Phase 1/2).
% Physics models (identical to phase 1/2).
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
