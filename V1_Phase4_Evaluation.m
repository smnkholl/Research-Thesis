%% ============================================================
%  V1_Phase4_Evaluation.m
%  Phase 4 – Vollstaendige Auswertung
%
%  Automatischer Loop ueber alle Abtastraten + Cross-Rate am Ende.
%  Erzeugt PDF, PNG@300dpi, SVG – je MIT und OHNE Legende.
%
%  Ordnerstruktur:
%    data/img/<rate>Hz/          – Anhangs-Plots (C.1–C.21)
%    data/img/<rate>Hz/legacy/   – zusaetzliche Legacy-Plots
%    data/img/Kap_6_Plots/      – Kapitel-6-Plots (128 Hz Referenzrate)
%    data/img/vergleiche/       – Cross-Rate Vergleiche (C.22–C.24)
%
%  USAGE: Einfach ausfuehren – laeuft automatisch alle Raten durch.
%         Falls nur eine Rate gewuenscht: rates_to_run anpassen.
%% ============================================================
%
%  Ablauf / Workflow:
%    1) Fuer jede Abtastrate (32/64/128/256 Hz) den Ordner Full_Run_<Hz>Hz
%       einlesen (Phase1 + Phase3_*.mat) und saemtliche Modelle auswerten.
%       Read Full_Run_<Hz>Hz folders (Phase1 + Phase3_*.mat) and evaluate
%       every model for each sampling rate.
%    2) Pro Modell: RMSE/MAE/R2 an Checkpoints (0.1..2.0 s), m-Step-RMSE,
%       Kreuzkorrelations-Lag, Lag-korrigierter RMSE, FDE (Final Displacement
%       Error) und Rechenzeit. CSVs + Plots werden pro Rate abgelegt.
%       Per model: RMSE/MAE/R2 at checkpoints, m-step RMSE, cross-correlation
%       lag, lag-corrected RMSE, FDE, and wall time. CSVs + plots are saved
%       per rate.
%    3) Cross-Rate-Plots am Ende (C.22-C.24): Kennzahlen ueber alle Abtastraten
%       hinweg, inkl. Kopien in den Kap-6-Ordner.
%       Cross-rate plots (C.22-C.24): metrics across all sampling rates,
%       including copies into the chapter-6 folder.
%
%  Metrik-Konvention / metric convention:
%    - Primaere Zustaende fuer Ranking: v_x, v_y, omega.
%      Primary states for the ranking: v_x, v_y, omega.
%    - Sekundaere Zustaende (psi, x, y) werden separat ausgewiesen.
%      Secondary states (psi, x, y) are reported separately.
%    - Avg_RMSE = Mittelwert ueber die primaeren Zustaende bei t = 2 s.
%      Avg_RMSE = mean over the primary states at t = 2 s.
clear; clc; close all;

%  Globale Konfiguration / global configuration
%% ================================================================
%  KONFIGURATION
%% ================================================================
project_root = "C:\Users\nikla\Documents\MATLAB\07_Forschungsarbeit_Ludmann_PoCV4c";
results_root = fullfile(project_root, "03_Results");

dir_map = containers.Map({32,64,128,256}, ...
    {fullfile(results_root,"Full_Run_32Hz"), ...
     fullfile(results_root,"Full_Run_64Hz"), ...
     fullfile(results_root,"Full_Run_128Hz"), ...
     fullfile(results_root,"Full_Run_256Hz")});

% === WELCHE RATEN LAUFEN SOLLEN ===
rates_to_run = [32, 64, 128, 256];

% === REFERENZRATE FUER KAPITEL 6 ===
kap6_rate = 128;

plot_visible = 'on';
do_save      = true;
do_close     = true;

% Globale Farben (konsistent ueberall)
KLASSEN_NAMEN  = {'Physik','AI_raw','AI_smo','Hybrid_raw','Hybrid_smo'};
KLASSEN_FARBEN = [0.30 0.30 0.30; 0.85 0.33 0.10; 0.93 0.69 0.13; ...
                  0.00 0.45 0.74; 0.49 0.18 0.56];
COLORS_BAR     = [0.2 0.4 0.8; 0.2 0.7 0.3; 0.8 0.3 0.2];

fprintf('=== PHASE 4 v4 FINAL (AUTO-LOOP) ===\n');
fprintf('Startzeit: %s\n', datestr(now));
fprintf('Raten: %s\n\n', mat2str(rates_to_run));

%  Haupt-Loop ueber alle Abtastraten / main loop over all sampling rates
%% ================================================================
%  LOOP UEBER ALLE RATEN
%% ================================================================
for iRate = 1:numel(rates_to_run)
    rate_hz = rates_to_run(iRate);
    fprintf('\n########################################\n');
    fprintf('  RATE: %d Hz  (%d/%d)\n', rate_hz, iRate, numel(rates_to_run));
    fprintf('########################################\n');
    
    run_single_rate(rate_hz, dir_map, results_root, kap6_rate, ...
        plot_visible, do_save, do_close, ...
        KLASSEN_NAMEN, KLASSEN_FARBEN, COLORS_BAR);
end

%  Cross-Rate-Auswertung am Ende / cross-rate comparison at the end
%% ================================================================
%  CROSS-RATE VERGLEICH (am Ende)
%% ================================================================
fprintf('\n########################################\n');
fprintf('  CROSS-RATE VERGLEICH\n');
fprintf('########################################\n');
run_cross_rate(results_root, do_save, plot_visible, do_close, ...
    KLASSEN_NAMEN, KLASSEN_FARBEN);

fprintf('\n=== ALLES FERTIG ===\n');
fprintf('Endzeit: %s\n', datestr(now));


%  Hauptfunktion: alle Metriken + Plots fuer EINE Abtastrate berechnen.
%  Main function: compute all metrics + plots for a SINGLE sampling rate.
%% ################################################################
%  HAUPTFUNKTION: EINE RATE AUSWERTEN
%% ################################################################
function run_single_rate(rate_hz, dir_map, results_root, kap6_rate, ...
        plot_visible, do_save, do_close, ...
        KLASSEN_NAMEN, KLASSEN_FARBEN, COLORS_BAR)

    % Ausgabestrukturen anlegen / set up output directories
    input_dir = dir_map(rate_hz);
    suffix = sprintf('%dhz', rate_hz);
    
    img_dir = fullfile(results_root,'data','img',sprintf('%dHz',rate_hz));
    csv_dir = fullfile(results_root,sprintf('Phase4_%03dHz',rate_hz));
    legDir  = fullfile(img_dir,'legacy');
    if ~exist(img_dir,'dir'); mkdir(img_dir); end
    if ~exist(csv_dir,'dir'); mkdir(csv_dir); end
    if ~exist(legDir,'dir');  mkdir(legDir);  end
    
    % Kap-6 Ordner (nur bei Referenzrate)
    is_kap6 = (rate_hz == kap6_rate);
    if is_kap6
        kap6Dir = fullfile(results_root,'data','img','Kap_6_Plots');
        if ~exist(kap6Dir,'dir'); mkdir(kap6Dir); end
    end
    
    % Zustands-Bezeichner + Hilfs-Mappings / state identifiers + lookup maps
    % fmap:  Anzeige-Name -> Feldname in D und R
    % units: Anzeige-Name -> physikalische Einheit
    % fn_state: Anzeige-Name -> Kurzform fuer Dateinamen
    states_pri = ["v_x","v_y","omega"];
    states_sec = ["psi","x","y"];
    states_all = [states_pri, states_sec];
    fmap  = struct('v_x','vx','v_y','vy','omega','r','psi','psi','x','x','y','y');
    units = struct('v_x','m/s','v_y','m/s','omega','rad/s','psi','rad','x','m','y','m');
    fn_state = struct('v_x','vx','v_y','vy','omega','r');
    
    %% 1. Phase 1 laden (neueste Datei der Rate)
    %% 1. Load Phase 1 (newest file for this rate)
    %% 1. PHASE 1 LADEN
    fprintf('[1/8] Lade Phase1...\n');
    files1 = dir(fullfile(input_dir,'Phase1_*.mat'));
    if isempty(files1), error('Phase1 nicht gefunden in %s!',input_dir); end
    [~,idx]=max([files1.datenum]);
    phase1_file=fullfile(input_dir,files1(idx).name);
    fprintf('  -> %s\n',files1(idx).name);
    
    load(phase1_file,'D','D_tr','par','ai','dt','fs','N','N_tr','horizon','horizon_s',...
        'checkpoint_s','checkpoint_idx','t_vec',...
        'R_STM','T_STM','R_DTM','T_DTM',...
        'run_STM','run_DTM','run_Hybrid','run_AIonly','vx_min');
    fprintf('  %d Hz | dt=%.4f s | N=%d | Horizont=%d\n',round(fs),dt,N,horizon);
    
    %% 2. Alle Phase3-Modelldateien einsammeln, Klassen zuordnen
    %% 2. Collect all Phase3 model files and assign model classes
    %% 2. MODELLE FINDEN
    fprintf('[2/8] Finde Modelle...\n');
    model_files=struct();
    if run_STM, model_files.STM=struct('file',phase1_file,'var_R','R_STM','var_T','T_STM'); end
    if run_DTM, model_files.DTM=struct('file',phase1_file,'var_R','R_DTM','var_T','T_DTM'); end
    files3=dir(fullfile(input_dir,'Phase3_*.mat'));
    files3=files3(~contains({files3.name},'meta'));
    for i=1:numel(files3)
        fp=fullfile(input_dir,files3(i).name);
        [~,fn]=fileparts(files3(i).name);
        tag=strrep(fn,'Phase3_','');
        model_files.(tag)=struct('file',fp,'var_R','R','var_T','T');
    end
    mn=fieldnames(model_files); n_models=numel(mn);
    fprintf('  %d Modelle\n',n_models);
    class_map=assign_model_classes(mn);
    
    %% 3. Metriken je Modell berechnen
    %% 3. Compute metrics for every model
    %  - Timing-Statistik (min/median/avg/...)
    %  - RMSE/MAE/R2 mit 95%-Chi2-CI an allen Checkpoints
    %  - m-Step-RMSE ueber den gesamten Horizont (fuer Fehlerverlauf-Plots)
    %  - Kreuzkorrelations-Lag + Lag-korrigierter RMSE (Phase vs. Amplitude)
    %  - FDE (Final Displacement Error) fuer (x,y)
    %  - Timing statistics (min/median/avg/...)
    %  - RMSE/MAE/R2 with 95%% chi-squared CI at all checkpoints
    %  - m-step RMSE across the full horizon (for error-growth plots)
    %  - Cross-correlation lag + lag-corrected RMSE (phase vs. amplitude)
    %  - FDE (Final Displacement Error) for (x,y)
    %% 3. METRIKEN BERECHNEN
    fprintf('[3/8] Berechne Metriken...\n');
    all_metrics={}; all_timing={}; timing_raw=cell(n_models,1);
    lag_rows={}; fde_rows={}; mstep_data={}; lagcorr_rows={};
    lag_max=round(0.5/dt);
    
    for iM=1:n_models
        mdl_name=mn{iM}; mf=model_files.(mdl_name);
        fprintf('  [%02d/%02d] %-25s',iM,n_models,mdl_name);
        tmp=load(mf.file,mf.var_R,mf.var_T);
        R=tmp.(mf.var_R); T=tmp.(mf.var_T);
        
        % Timing
        tv=T.per_start_s; tv=tv(tv>0)*1000;
        if ~isempty(tv)
            all_timing(end+1,:)={mdl_name,min(tv),prctile(tv,25),median(tv),...
                mean(tv),prctile(tv,75),max(tv),std(tv),mean(tv)<(dt*1000),...
                class_map.(mdl_name)};
            timing_raw{iM}=tv;
        end
        
        % Metriken an Checkpoints
        for iC=1:numel(checkpoint_idx)
            step=checkpoint_idx(iC);
            kmax=min(N-step-1,size(R.vx,1));
            if kmax<1, continue; end
            kk=(1:kmax)'; idx_m=kk+step;
            for iS=1:numel(states_all)
                st=states_all(iS); fnf=fmap.(st);
                if ~isfield(R,fnf), continue; end
                m=get_meas(D,st,idx_m); p=R.(fnf)(kk,step);
                ok=~isnan(p)&~isnan(m); if sum(ok)<10, continue; end
                err=p(ok)-m(ok); m_ok=m(ok); ns=sum(ok);
                rmse_v=sqrt(mean(err.^2)); mae_v=mean(abs(err));
                ss_r=sum(err.^2); ss_t=sum((m_ok-mean(m_ok)).^2);
                r2_v=1-ss_r/(ss_t+eps);
                ci_lo=rmse_v*sqrt((ns-1)/chi2inv(0.975,ns-1));
                ci_hi=rmse_v*sqrt((ns-1)/chi2inv(0.025,ns-1));
                is_pri=any(strcmp(st,states_pri));
                all_metrics(end+1,:)={mdl_name,char(st),checkpoint_s(iC),...
                    rmse_v,mae_v,r2_v,ci_lo,ci_hi,ns,is_pri,class_map.(mdl_name)};
            end
        end
        
        % m-Step
        nms=min(N-horizon-1,size(R.vx,1));
        if nms>0
            kk_ms=(1:nms)';
            for iS=1:numel(states_pri)
                st=states_pri(iS); fnf=fmap.(st);
                if ~isfield(R,fnf), continue; end
                for sm=1:horizon
                    im=kk_ms+sm; mm=get_meas(D,st,im); pm=R.(fnf)(kk_ms,sm);
                    ok=~isnan(pm)&~isnan(mm);
                    if sum(ok)>10
                        mstep_data(end+1,:)={mdl_name,char(st),sm,sm*dt,...
                            sqrt(mean((pm(ok)-mm(ok)).^2))};
                    end
                end
            end
        end
        
        % Lag
        sl=horizon; kml=min(N-sl-1,size(R.vx,1));
        if kml>=lag_max*3
            kkl=(1:kml)'; idl=kkl+sl;
            for st=states_pri
                fnf=fmap.(st); if ~isfield(R,fnf), continue; end
                ml=get_meas(D,st,idl); pl=R.(fnf)(kkl,sl);
                okl=~isnan(pl)&~isnan(ml); if sum(okl)<lag_max*3, continue; end
                pm2=pl(okl)-mean(pl(okl)); mm2=ml(okl)-mean(ml(okl));
                [c,lv]=xcorr(pm2,mm2,lag_max,'coeff'); [~,im2]=max(c);
                lag_rows(end+1,:)={mdl_name,char(st),lv(im2),lv(im2)*dt,c(im2),...
                    class_map.(mdl_name)};
                ol=lv(im2); eo=sqrt(mean((pl(okl)-ml(okl)).^2));
                if ol~=0
                    p_ok=pl(okl); m_ok2=ml(okl); al=abs(ol); nok=numel(p_ok);
                    if nok>al+10
                        if ol>0, ec=p_ok(1:end-al)-m_ok2(al+1:end);
                        else, ec=p_ok(al+1:end)-m_ok2(1:end-al); end
                        rc=sqrt(mean(ec.^2)); dp=100*(rc-eo)/eo;
                        ep=0; if eo>rc, ep=sqrt(eo^2-rc^2); end
                        lagcorr_rows(end+1,:)={mdl_name,char(st),ol,eo,rc,dp,ep,rc};
                    end
                end
            end
        end
        
        % FDE
        if isfield(R,'x')&&isfield(R,'y')
            nst=min(N-horizon-1,min(size(R.x,1),size(R.y,1)));
            if nst>10
                kkt=(1:nst)';
                for iC=1:numel(checkpoint_idx)
                    stt=checkpoint_idx(iC); if stt>size(R.x,2), continue; end
                    idt=kkt+stt;
                    mx=D.x(idt); my=D.y(idt);
                    px=R.x(kkt,stt); py=R.y(kkt,stt);
                    okt=~isnan(px)&~isnan(py)&~isnan(mx)&~isnan(my);
                    if sum(okt)>10
                        de=sqrt((px(okt)-mx(okt)).^2+(py(okt)-my(okt)).^2);
                        fde_rows(end+1,:)={mdl_name,checkpoint_s(iC),...
                            mean(de),max(de),std(de),sum(okt),class_map.(mdl_name)};
                    end
                end
            end
        end
        clear tmp R T; fprintf(' OK\n');
    end
    
    %% 4. Ergebnis-Tabellen bauen + als CSV speichern
    %% 4. Build result tables and export them as CSV
    %% 4. TABELLEN + CSVs
    fprintf('[4/8] Tabellen...\n');
    T_eval=cell2table(all_metrics,'VariableNames',...
        {'Modell','State','t_s','RMSE','MAE','R2','CI_low','CI_high','N_samples','Is_Primary','Klasse'});
    T_timing=cell2table(all_timing,'VariableNames',...
        {'Modell','min_ms','p25_ms','median_ms','avg_ms','p75_ms','max_ms','std_ms','Echtzeit','Klasse'});
    T_lag=table(); T_fde=table(); T_mstep=table(); T_lagcorr=table();
    if ~isempty(lag_rows), T_lag=cell2table(lag_rows,'VariableNames',{'Modell','State','Lag_smp','Lag_s','Corr','Klasse'}); end
    if ~isempty(fde_rows), T_fde=cell2table(fde_rows,'VariableNames',{'Modell','t_s','FDE','FDE_max','FDE_std','N_samples','Klasse'}); end
    if ~isempty(mstep_data), T_mstep=cell2table(mstep_data,'VariableNames',{'Modell','State','Step','t_s','RMSE'}); end
    if ~isempty(lagcorr_rows), T_lagcorr=cell2table(lagcorr_rows,'VariableNames',{'Modell','State','Lag_smp','RMSE_orig','RMSE_corr','Delta_pct','Err_Phase','Err_Ampl'}); end
    
    % Ranking-Tabelle: Avg_RMSE ueber (v_x, v_y, omega) bei 2 s
    % Ranking table: Avg_RMSE over (v_x, v_y, omega) at 2 s
    % Ranking
    m2s=T_eval.t_s==2.0&T_eval.Is_Primary; T2=T_eval(m2s,:);
    mu=unique(T2.Modell,'stable'); rd=zeros(numel(mu),2); klr=cell(numel(mu),1);
    for i=1:numel(mu), mk=strcmp(T2.Modell,mu{i}); rd(i,1)=mean(T2.RMSE(mk),'omitnan'); rd(i,2)=mean(T2.R2(mk),'omitnan'); klr{i}=class_map.(mu{i}); end
    T_rank=table(mu,klr,rd(:,1),rd(:,2),'VariableNames',{'Modell','Klasse','Avg_RMSE','Avg_R2'});
    T_rank=sortrows(T_rank,'Avg_RMSE','ascend');
    T_rawsmooth=build_raw_vs_smooth_table(T_eval,states_pri);
    T_pairs=build_pairwise_table(T_eval,mn,states_pri);
    
    writetable(T_eval,fullfile(csv_dir,'Metriken_Alle.csv'));
    writetable(T_timing,fullfile(csv_dir,'Timing.csv'));
    writetable(T_rank,fullfile(csv_dir,'Ranking.csv'));
    if height(T_lag)>0, writetable(T_lag,fullfile(csv_dir,'Lag.csv')); end
    if height(T_fde)>0, writetable(T_fde,fullfile(csv_dir,'FDE.csv')); end
    if height(T_mstep)>0, writetable(T_mstep,fullfile(csv_dir,'mStep_RMSE.csv')); end
    if height(T_lagcorr)>0, writetable(T_lagcorr,fullfile(csv_dir,'LagKorrektur.csv')); end
    if height(T_rawsmooth)>0, writetable(T_rawsmooth,fullfile(csv_dir,'RawVsSmooth.csv')); end
    if height(T_pairs)>0, writetable(T_pairs,fullfile(csv_dir,'Paarvergleiche.csv')); end
    save(fullfile(csv_dir,'Timing_raw.mat'),'timing_raw','mn');
    
    % Konsole
    fprintf('\n--- RANKING @ %d Hz ---\n',rate_hz);
    for i=1:height(T_rank)
        fprintf('%2d. %-28s [%-10s] RMSE:%.6f R2:%+.4f\n',...
            i,T_rank.Modell{i},T_rank.Klasse{i},T_rank.Avg_RMSE(i),T_rank.Avg_R2(i));
    end
    
    cm_all=lines(n_models);
    best_pc=find_best_per_class(T_rank,KLASSEN_NAMEN);
    
    %% 5. Anhangs-Plots C.1-C.21 (jede Rate)
    %% 5. Appendix plots C.1-C.21 (per rate)
    %  C.1/C.2 RMSE-Balken pro Modell; C.3-C.8 klassengemittelte RMSE/R2 vs.
    %  Horizont; C.9/C.10 FDE vs. Horizont; C.11 Trajektorie; C.12-C.15 Lag;
    %  C.16/C.17 Rechenzeit-Boxplot; C.18-C.21 Raw-vs-Smooth.
    %  C.1/C.2 per-model RMSE bars; C.3-C.8 class-mean RMSE/R2 vs. horizon;
    %  C.9/C.10 FDE vs. horizon; C.11 trajectories; C.12-C.15 lag analysis;
    %  C.16/C.17 timing boxplot; C.18-C.21 raw-vs-smooth comparison.
    %% ============================================================
    %  5. ANHANG-PLOTS (C.1–C.17 + C.18–C.21)
    %% ============================================================
    fprintf('[5/8] Anhangs-Plots...\n');
    
    % --- C.1/C.2: RMSE Balken ---
    fprintf('  rmse_balken...\n');
    [sorted_mn,short_labels,group_bounds,group_labels]=sort_models_for_bar(mn,class_map);
    ns=numel(sorted_mn);
    bd=nan(ns,numel(states_pri));
    for i=1:ns, for j=1:numel(states_pri)
        mk=strcmp(T_eval.Modell,sorted_mn{i})&strcmp(T_eval.State,states_pri(j))&T_eval.t_s==2.0;
        if any(mk), bd(i,j)=T_eval.RMSE(mk); end
    end, end
    fig=figure('Position',[50 50 max(1200,ns*60) 620],'Visible',plot_visible);
    b=bar(bd,'grouped');
    for j=1:3, b(j).FaceColor=COLORS_BAR(j,:); end
    set(gca,'XTick',1:ns,'XTickLabel',short_labels,'XTickLabelRotation',45,'FontSize',7,'TickLabelInterpreter','none');
    ylabel('[RMSE]'); grid on;
    title(sprintf('RMSE aller Modelle @ t = 2.0 s  (%d Hz)',rate_hz));
    legend({'[v_x] in m/s','[v_y] in m/s','[\omega] in rad/s'},'Location','northeastoutside');
    ax=gca; yl=ax.YLim; yg=yl(1)-0.10*(yl(2)-yl(1));
    for ig=1:numel(group_labels)
        text(mean(group_bounds{ig}),yg,group_labels{ig},'HorizontalAlignment','center','FontSize',8,'FontWeight','bold','Interpreter','none');
        if ig<numel(group_labels), xline(group_bounds{ig}(end)+0.5,'k-','LineWidth',0.5,'HandleVisibility','off'); end
    end
    save_all(fig,img_dir,sprintf('rmse_balken_%s',suffix),do_save,do_close);
    if is_kap6, save_kap6(img_dir,sprintf('rmse_balken_%s',suffix),kap6Dir,'H06a_Vergleich_nachModell'); end
    
    % --- C.3–C.6: RMSE vs Horizont (klassengemittelt) ---
    fprintf('  rmse_horizont...\n');
    for iS=1:numel(states_pri)
        st=states_pri(iS);
        fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik}; avg=nan(numel(checkpoint_s),1);
            for iC=1:numel(checkpoint_s)
                mk=strcmp(T_eval.Klasse,kl)&strcmp(T_eval.State,st)&T_eval.t_s==checkpoint_s(iC);
                if any(mk), avg(iC)=mean(T_eval.RMSE(mk)); end
            end
            plot(checkpoint_s,avg,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
        end
        xlabel('[t] in s'); ylabel(sprintf('RMSE(%s) in %s',tex_state(st),units.(st)));
        title(sprintf('Klassengemittelte RMSE: %s  (%d Hz)',tex_state(st),rate_hz));
        legend('Location','northeastoutside','FontSize',8);
        save_all(fig,img_dir,sprintf('rmse_horizont_%s_%s',fn_state.(st),suffix),do_save,do_close);
        if is_kap6, save_kap6(img_dir,sprintf('rmse_horizont_%s_%s',fn_state.(st),suffix),kap6Dir,sprintf('H03_RMSE_%s',fn_state.(st))); end
    end
    
    % --- C.7/C.8: R2 vs Horizont ---
    fprintf('  r2_horizont...\n');
    fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
    for ik=1:numel(KLASSEN_NAMEN)
        kl=KLASSEN_NAMEN{ik}; avg=nan(numel(checkpoint_s),1);
        for iC=1:numel(checkpoint_s)
            mk=strcmp(T_eval.Klasse,kl)&T_eval.t_s==checkpoint_s(iC)&T_eval.Is_Primary;
            if any(mk), avg(iC)=mean(T_eval.R2(mk),'omitnan'); end
        end
        plot(checkpoint_s,avg,'-s','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
    end
    xlabel('[t] in s'); ylabel('[R^2]');
    title(sprintf('Klassengemittelte R^2  (%d Hz)',rate_hz));
    legend('Location','northeastoutside','FontSize',8); ylim([0 1]); yline(1,'k:','HandleVisibility','off');
    save_all(fig,img_dir,sprintf('r2_horizont_%s',suffix),do_save,do_close);
    if is_kap6
        for iS=1:numel(states_pri)
            st=states_pri(iS);
            fig2=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
            for ik=1:numel(KLASSEN_NAMEN)
                kl=KLASSEN_NAMEN{ik}; avg=nan(numel(checkpoint_s),1);
                for iC=1:numel(checkpoint_s)
                    mk=strcmp(T_eval.Klasse,kl)&strcmp(T_eval.State,st)&T_eval.t_s==checkpoint_s(iC);
                    if any(mk), avg(iC)=mean(T_eval.R2(mk),'omitnan'); end
                end
                plot(checkpoint_s,avg,'-s','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
            end
            xlabel('[t] in s'); ylabel('[R^2]'); ylim([0 1]); yline(1,'k:','HandleVisibility','off');
            title(sprintf('R^2: %s  (%d Hz)',tex_state(st),rate_hz));
            legend('Location','northeastoutside','FontSize',8);
            save_all(fig2,kap6Dir,sprintf('H04_R2_%s',fn_state.(st)),do_save,do_close);
        end
    end
    
    % --- C.9/C.10: FDE vs Horizont ---
    if height(T_fde)>0
        fprintf('  fde_horizont...\n');
        fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik}; avg=nan(numel(checkpoint_s),1);
            for iC=1:numel(checkpoint_s)
                mk=strcmp(T_fde.Klasse,kl)&T_fde.t_s==checkpoint_s(iC);
                if any(mk), avg(iC)=mean(T_fde.FDE(mk)); end
            end
            plot(checkpoint_s,avg,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
        end
        xlabel('[t] in s'); ylabel('[FDE] in m');
        title(sprintf('Klassengemittelte FDE vs. Horizont  (%d Hz)',rate_hz));
        legend('Location','northeastoutside','FontSize',8);
        save_all(fig,img_dir,sprintf('fde_horizont_%s',suffix),do_save,do_close);
    end
    
    % --- C.11: Trajektorie ---
    fprintf('  trajektorie...\n');
    fig=figure('Position',[100 100 750 650],'Visible',plot_visible);
    plot(D.x,D.y,'k-','LineWidth',1.5); hold on; grid on; axis equal;
    plot(D.x(1),D.y(1),'go','MarkerSize',10,'LineWidth',2);
    plot(D.x(end),D.y(end),'rx','MarkerSize',10,'LineWidth',2);
    xlabel('[x] in m'); ylabel('[y] in m');
    title(sprintf('Referenz-Trajektorie  (%d Hz)',rate_hz));
    legend({'Trajektorie','Start','Ende'},'Location','northeastoutside');
    save_all(fig,img_dir,sprintf('trajektorie_referenz_%s',suffix),do_save,do_close);
    if is_kap6, save_kap6(img_dir,sprintf('trajektorie_referenz_%s',suffix),kap6Dir,'H01_Trajektorie'); end
    
    best_hyb_stm='';
    if height(T_fde)>0
        f2=T_fde(T_fde.t_s==2.0,:);
        mh=startsWith(f2.Modell,'STM_')&contains(f2.Klasse,'Hybrid');
        if any(mh), sub=f2(mh,:); [~,ib]=min(sub.FDE); best_hyb_stm=sub.Modell{ib}; end
    end
    
    if isfield(model_files,'STM')
        fig=figure('Position',[100 100 750 650],'Visible',plot_visible);
        plot(D.x,D.y,'k-','LineWidth',1.2); hold on; grid on; axis equal;
        ks=min(N-horizon-1,size(R_STM.x,1)); kks=(1:ks)';
        oks=~isnan(R_STM.x(kks,horizon))&~isnan(R_STM.y(kks,horizon));
        plot(R_STM.x(kks(oks),horizon),R_STM.y(kks(oks),horizon),'.','Color',[.8 .2 .2],'MarkerSize',2);
        le={'Referenz','STM @ 2 s'};
        if ~isempty(best_hyb_stm)&&isfield(model_files,best_hyb_stm)
            mfh=model_files.(best_hyb_stm); Rh=load(mfh.file,mfh.var_R); Rh=Rh.(mfh.var_R);
            kh=min(ks,size(Rh.x,1)); kkh=(1:kh)';
            okh=~isnan(Rh.x(kkh,horizon))&~isnan(Rh.y(kkh,horizon));
            plot(Rh.x(kkh(okh),horizon),Rh.y(kkh(okh),horizon),'.','Color',[0 .45 .74],'MarkerSize',2);
            le{end+1}=safe_label(best_hyb_stm); clear Rh;
        end
        xlabel('[x] in m'); ylabel('[y] in m');
        title(sprintf('Praedizierte Positionen @ 2 s  (%d Hz)',rate_hz));
        legend(le,'Location','northeastoutside','FontSize',8);
        save_all(fig,img_dir,sprintf('trajektorie_stm_%s',suffix),do_save,do_close);
        if is_kap6, save_kap6(img_dir,sprintf('trajektorie_stm_%s',suffix),kap6Dir,'H01_Trajektorie_STM'); end
        
        % Error
        fig=figure('Position',[100 100 1050 420],'Visible',plot_visible); hold on; grid on;
        ke=min(N-horizon-1,size(R_STM.x,1)); kke=(1:ke)'; ide=kke+horizon; te=(ide-1)*dt;
        fdes=sqrt((R_STM.x(kke,horizon)-D.x(ide)).^2+(R_STM.y(kke,horizon)-D.y(ide)).^2);
        oke=~isnan(fdes);
        plot(te(oke),abs(fdes(oke)),'r-','LineWidth',.8,'DisplayName','STM');
        if ~isempty(best_hyb_stm)&&isfield(model_files,best_hyb_stm)
            mfh2=model_files.(best_hyb_stm); Rh2=load(mfh2.file,mfh2.var_R); Rh2=Rh2.(mfh2.var_R);
            kh2=min(ke,size(Rh2.x,1)); kkh2=(1:kh2)'; idh2=kkh2+horizon; th2=(idh2-1)*dt;
            fdeh=sqrt((Rh2.x(kkh2,horizon)-D.x(idh2)).^2+(Rh2.y(kkh2,horizon)-D.y(idh2)).^2);
            okh2=~isnan(fdeh);
            plot(th2(okh2),abs(fdeh(okh2)),'-','Color',[0 .45 .74],'LineWidth',.8,'DisplayName',safe_label(best_hyb_stm));
            clear Rh2;
        end
        xlabel('[t] in s'); ylabel('[FDE] in m');
        title(sprintf('Positionsfehler (FDE) @ 2 s  (%d Hz)',rate_hz));
        legend('Location','northeastoutside','FontSize',8);
        save_all(fig,img_dir,sprintf('trajektorie_error_%s',suffix),do_save,do_close);
        if is_kap6, save_kap6(img_dir,sprintf('trajektorie_error_%s',suffix),kap6Dir,'H01_Trajektorie_error_STM'); end
    end
    
    % --- C.12–C.15: Lag-Analyse ---
    if height(T_lag)>0
        fprintf('  lag_analyse...\n');
        for iS=1:numel(states_pri)
            st=states_pri(iS);
            sub=T_lag(strcmp(T_lag.State,st),:);
            if height(sub)==0, continue; end
            sub=sortrows(sub,'Lag_smp','ascend');
            fig=figure('Position',[100 100 950 max(400,height(sub)*22)],'Visible',plot_visible);
            nsub=height(sub);
            cats=categorical(cellfun(@(x)strrep(x,'_','\_'),sub.Modell,'UniformOutput',false),...
                cellfun(@(x)strrep(x,'_','\_'),sub.Modell,'UniformOutput',false),'Ordinal',true);
            bh=barh(cats,sub.Lag_smp);
            bc=zeros(nsub,3);
            for ir=1:nsub, ki=find(strcmp(KLASSEN_NAMEN,sub.Klasse{ir})); if ~isempty(ki), bc(ir,:)=KLASSEN_FARBEN(ki,:); else, bc(ir,:)=[.5 .5 .5]; end, end
            if isprop(bh,'CData'), bh.CData=bc; bh.FaceColor='flat'; end
            hold on; grid on; xline(0,'k--','LineWidth',1);
            for ir=1:nsub, xp=sub.Lag_smp(ir); text(xp+sign(xp+eps)*0.3,ir,sprintf('r=%.3f',sub.Corr(ir)),'FontSize',7,'VerticalAlignment','middle'); end
            xlabel('[Lag] in Samples');
            title(sprintf('Lag-Analyse: %s @ t = %.1f s  (%d Hz)',tex_state(st),horizon_s,rate_hz));
            save_all(fig,img_dir,sprintf('lag_analyse_%s_%s',fn_state.(st),suffix),do_save,do_close);
        end
    end
    
    % --- C.16/C.17: Rechenzeit Boxplot ---
    fprintf('  rechenzeit_boxplot...\n');
    fig=figure('Position',[100 100 1050 max(500,n_models*25)],'Visible',plot_visible);
    tv_all=[]; tg_all={};
    for i=1:n_models
        if ~isempty(timing_raw{i})
            tvi=timing_raw{i}; tvc=tvi(tvi<=prctile(tvi,99));
            tv_all=[tv_all;tvc(:)]; tg_all=[tg_all;repmat(mn(i),numel(tvc),1)];
        end
    end
    if ~isempty(tv_all)
        boxplot(tv_all,tg_all,'Orientation','horizontal','PlotStyle','compact','Symbol','');
        hold on; grid on; xline(dt*1000,'r-','LineWidth',2.5);
        text(dt*1000*1.05,0.5,sprintf('Echtzeitgrenze (%.2f ms)',dt*1000),'Color','r','FontSize',9,'VerticalAlignment','bottom');
        xlabel('[Berechnungszeit] in ms');
        title(sprintf('Berechnungszeit-Verteilung  (%d Hz)',rate_hz));
        ax=gca; yt=cellstr(ax.YTickLabel);
        ax.YTickLabel=cellfun(@(x)strrep(x,'_','\_'),yt,'UniformOutput',false);
    end
    save_all(fig,img_dir,sprintf('rechenzeit_boxplot_%s',suffix),do_save,do_close);
    if is_kap6, save_kap6(img_dir,sprintf('rechenzeit_boxplot_%s',suffix),kap6Dir,'H05_Timing_Bar'); end
    
    % --- C.18–C.21: Raw vs. Smooth Balken ---
    if height(T_rawsmooth)>0
        fprintf('  raw_vs_smooth...\n');
        fig=figure('Position',[50 50 1300 550],'Visible',plot_visible);
        bdd=[T_rawsmooth.Delta_pct_vx,T_rawsmooth.Delta_pct_vy,T_rawsmooth.Delta_pct_omega];
        br=bar(bdd,'grouped');
        for j=1:3, br(j).FaceColor=COLORS_BAR(j,:); end
        set(gca,'XTickLabel',cellfun(@(x)strrep(x,'_','\_'),T_rawsmooth.Paar,'UniformOutput',false),'XTickLabelRotation',45);
        grid on; hold on; yline(0,'k-','LineWidth',1);
        ylabel('[\Delta RMSE] in %  (positiv = smooth schlechter)');
        title(sprintf('Raw vs. Smooth @ t = 2.0 s  (%d Hz)',rate_hz));
        legend({'[v_x]','[v_y]','[\omega]'},'Location','northeastoutside');
        save_all(fig,img_dir,sprintf('raw_vs_smooth_%s',suffix),do_save,do_close);
    end
    
    %% 6. Spezialplots fuer Kapitel 6 (nur bei Referenzrate 128 Hz)
    %% 6. Chapter-6 specific plots (only at reference rate 128 Hz)
    %% ============================================================
    %  6. KAP-6 SPEZIAL-PLOTS (nur bei Referenzrate)
    %% ============================================================
    if is_kap6
        fprintf('[6/8] Kap-6-Plots...\n');
        
        % Abb 6.2: Meas vs Pred (STM + bestes Hybrid) je vx, vy, omega
        fprintf('  Abb 6.2: Meas vs Pred...\n');
        best_hyb_all = best_pc.Hybrid_raw;
        for iS=1:numel(states_pri)
            st=states_pri(iS); fnf=fmap.(st);
            kmax_p=N-horizon-1; kkp=(1:kmax_p)'; idp=kkp+horizon;
            tp=(idp-1)*dt; mp=get_meas(D,st,idp);
            fig=figure('Position',[100 100 500 350],'Visible',plot_visible); hold on; grid on;
            plot(tp,mp,'k-','LineWidth',1.3,'DisplayName','Messung');
            % STM
            if isfield(model_files,'STM')
                pr_stm=R_STM.(fnf)(1:min(kmax_p,size(R_STM.(fnf),1)),horizon);
                tp_s=((1:numel(pr_stm))'+horizon-1)*dt;
                plot(tp_s,pr_stm,'r--','LineWidth',1,'DisplayName','STM');
            end
            % Bestes Hybrid
            if ~isempty(best_hyb_all)&&isfield(model_files,best_hyb_all)
                mfb=model_files.(best_hyb_all); Rb=load(mfb.file,mfb.var_R); Rb=Rb.(mfb.var_R);
                if isfield(Rb,fnf)
                    kmb=min(kmax_p,size(Rb.(fnf),1));
                    plot(((1:kmb)'+horizon-1)*dt,Rb.(fnf)(1:kmb,horizon),'b--','LineWidth',1,'DisplayName',safe_label(best_hyb_all));
                end
                clear Rb;
            end
            xlabel('[t] in s'); ylabel(sprintf('[%s] in %s',tex_state(st),units.(st)));
            title(sprintf('Messung vs. Vorhersage @ 2 s: %s',tex_state(st)));
            legend('Location','northeastoutside','FontSize',7);
            save_all(fig,kap6Dir,sprintf('Abb62_%s',fn_state.(st)),do_save,do_close);
        end
        
        % Abb 6.6: RMSE ueber Abtastraten -> wird im Cross-Rate erzeugt
        % (wird dort als Kopie in Kap_6_Plots gelegt)
    end
    
    %% 7. Legacy-Plots (zusaetzliche Visualisierungen)
    %% 7. Legacy plots (additional visualisations)
    %% ============================================================
    %  7. LEGACY-PLOTS
    %% ============================================================
    fprintf('[7/8] Legacy-Plots...\n');
    
    % L01 Eingangsdaten
    fig=figure('Position',[50 50 1400 850],'Visible',plot_visible);
    subplot(4,1,1); plot(t_vec,D.delta*180/pi,'b-','LineWidth',.8); grid on; ylabel('[\delta] in deg'); title('Lenkwinkel'); xlim([0 t_vec(end)]);
    subplot(4,1,2); plot(t_vec,D.vx,'r-','LineWidth',.8); grid on; ylabel('[v_x] in m/s'); title('Laengsgeschwindigkeit'); xlim([0 t_vec(end)]);
    subplot(4,1,3); plot(t_vec,D.vy,'g-','LineWidth',.8); grid on; ylabel('[v_y] in m/s'); title('Quergeschwindigkeit'); xlim([0 t_vec(end)]);
    subplot(4,1,4); plot(t_vec,D.r*180/pi,'m-','LineWidth',.8); grid on; ylabel('[\omega] in deg/s'); xlabel('[t] in s'); title('Gierrate'); xlim([0 t_vec(end)]);
    sgtitle(sprintf('Eingangsdaten @ %d Hz',round(fs)),'FontSize',14,'FontWeight','bold');
    save_all(fig,legDir,sprintf('eingangsdaten_%s',suffix),do_save,do_close);
    
    % L02 RMSE per model mit CI
    for iS=1:numel(states_pri)
        st=states_pri(iS);
        fig=figure('Position',[50 50 1200 550],'Visible',plot_visible); hold on; grid on;
        for i=1:n_models
            mk=strcmp(T_eval.Modell,mn{i})&strcmp(T_eval.State,st)&T_eval.Is_Primary;
            if any(mk), errorbar(T_eval.t_s(mk),T_eval.RMSE(mk),T_eval.RMSE(mk)-T_eval.CI_low(mk),T_eval.CI_high(mk)-T_eval.RMSE(mk),'-o','Color',cm_all(i,:),'LineWidth',1,'MarkerSize',4,'DisplayName',safe_label(mn{i}),'CapSize',3); end
        end
        xlabel('[t] in s'); ylabel(sprintf('RMSE(%s) in %s',tex_state(st),units.(st)));
        title(sprintf('RMSE %s mit 95%%-CI  (%d Hz)',tex_state(st),rate_hz));
        legend('Location','northeastoutside','FontSize',6);
        save_all(fig,legDir,sprintf('rmse_ci_%s_%s',fn_state.(st),suffix),do_save,do_close);
    end
    
    % L03 R2 per model
    for iS=1:numel(states_pri)
        st=states_pri(iS);
        fig=figure('Position',[50 50 1200 550],'Visible',plot_visible); hold on; grid on;
        yline(0,'k--','HandleVisibility','off'); yline(1,'k:','HandleVisibility','off');
        for i=1:n_models
            mk=strcmp(T_eval.Modell,mn{i})&strcmp(T_eval.State,st)&T_eval.Is_Primary;
            if any(mk), plot(T_eval.t_s(mk),T_eval.R2(mk),'-s','Color',cm_all(i,:),'LineWidth',1,'MarkerSize',4,'DisplayName',safe_label(mn{i})); end
        end
        xlabel('[t] in s'); ylabel('[R^2]'); ylim([0 1]);
        title(sprintf('R^2 %s  (%d Hz)',tex_state(st),rate_hz));
        legend('Location','northeastoutside','FontSize',6);
        save_all(fig,legDir,sprintf('r2_model_%s_%s',fn_state.(st),suffix),do_save,do_close);
    end
    
    % L04 Lag-Korrektur
    if height(T_lagcorr)>0
        fig=figure('Position',[50 50 1400 550],'Visible',plot_visible);
        cats_lc=categorical(strcat(T_lagcorr.Modell,{' | '},T_lagcorr.State));
        cats_lc=reordercats(cats_lc,strcat(T_lagcorr.Modell,{' | '},T_lagcorr.State));
        subplot(1,2,1); barh(cats_lc,[T_lagcorr.RMSE_orig,T_lagcorr.RMSE_corr],'grouped');
        xlabel('[RMSE]'); title('Original vs. Lag-korrigiert'); legend({'Original','Korrigiert'},'Location','northeastoutside'); grid on;
        subplot(1,2,2); barh(cats_lc,T_lagcorr.Delta_pct); xlabel('[\Delta RMSE] in %'); title('Verbesserung'); grid on; hold on; xline(0,'k--');
        sgtitle(sprintf('Lag-Korrektur  (%d Hz)',rate_hz));
        save_all(fig,legDir,sprintf('lag_korrektur_%s',suffix),do_save,do_close);
    end
    
    % L05 Klassenvergleich
    fig=figure('Position',[50 50 1100 500],'Visible',plot_visible);
    kr=nan(numel(KLASSEN_NAMEN),numel(states_pri));
    for ik=1:numel(KLASSEN_NAMEN), for js=1:numel(states_pri)
        mk=strcmp(T_eval.Klasse,KLASSEN_NAMEN{ik})&strcmp(T_eval.State,states_pri(js))&T_eval.t_s==2.0;
        if any(mk), kr(ik,js)=mean(T_eval.RMSE(mk)); end
    end, end
    b6=bar(kr,'grouped'); for j=1:3, b6(j).FaceColor=COLORS_BAR(j,:); end
    set(gca,'XTickLabel',cellfun(@(x)strrep(x,'_','\_'),KLASSEN_NAMEN,'UniformOutput',false));
    ylabel('[RMSE]'); grid on;
    title(sprintf('Modellklassenvergleich @ 2.0 s  (%d Hz)',rate_hz));
    legend({'[v_x] in m/s','[v_y] in m/s','[\omega] in rad/s'},'Location','northeastoutside');
    save_all(fig,legDir,sprintf('klassenvergleich_%s',suffix),do_save,do_close);
    
    % L06 m-Step
    if height(T_mstep)>0
        for iS=1:numel(states_pri)
            st=states_pri(iS);
            fig=figure('Position',[50 50 1200 550],'Visible',plot_visible); hold on; grid on;
            for i=1:n_models
                mk=strcmp(T_mstep.Modell,mn{i})&strcmp(T_mstep.State,st);
                if any(mk), plot(T_mstep.t_s(mk),T_mstep.RMSE(mk),'-','Color',cm_all(i,:),'LineWidth',.8,'DisplayName',safe_label(mn{i})); end
            end
            xlabel('[t] in s'); ylabel(sprintf('RMSE(%s) in %s',tex_state(st),units.(st)));
            title(sprintf('m-Step Fehlerverlauf: %s  (%d Hz)',tex_state(st),rate_hz));
            legend('Location','northeastoutside','FontSize',6);
            save_all(fig,legDir,sprintf('mstep_%s_%s',fn_state.(st),suffix),do_save,do_close);
        end
    end
    
    % L07 Sekundaere Zustaende
    fig=figure('Position',[50 50 1300 550],'Visible',plot_visible);
    bsec=nan(n_models,numel(states_sec));
    for i=1:n_models, for j=1:numel(states_sec)
        mk=strcmp(T_eval.Modell,mn{i})&strcmp(T_eval.State,states_sec(j))&T_eval.t_s==2.0;
        if any(mk), bsec(i,j)=T_eval.RMSE(mk); end
    end, end
    bar(bsec,'grouped');
    set(gca,'XTickLabel',cellfun(@(x)strrep(x,'_','\_'),mn,'UniformOutput',false),'XTickLabelRotation',45,'FontSize',7);
    grid on; ylabel('[RMSE]');
    title(sprintf('Sekundaere Zustaende @ 2.0 s  (%d Hz)',rate_hz));
    legend(states_sec,'Location','northeastoutside');
    save_all(fig,legDir,sprintf('sekundaer_rmse_%s',suffix),do_save,do_close);
    
    % L08 Effizienz-Scatter
    if height(T_rank)>0&&height(T_timing)>0
        fig=figure('Position',[50 50 1000 650],'Visible',plot_visible); hold on; grid on;
        km={'s','o','o','^','^'};
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik};
            for ir=1:height(T_rank)
                if ~strcmp(T_rank.Klasse{ir},kl), continue; end
                mdl=T_rank.Modell{ir}; tmk=strcmp(T_timing.Modell,mdl);
                if ~any(tmk), continue; end
                plot(T_timing.avg_ms(tmk),T_rank.Avg_RMSE(ir),km{ik},'Color',KLASSEN_FARBEN(ik,:),'MarkerFaceColor',KLASSEN_FARBEN(ik,:),'MarkerSize',8,'HandleVisibility','off');
                text(T_timing.avg_ms(tmk)*1.05,T_rank.Avg_RMSE(ir),safe_label(mdl),'FontSize',6,'Color',KLASSEN_FARBEN(ik,:));
            end
            plot(NaN,NaN,km{ik},'Color',KLASSEN_FARBEN(ik,:),'MarkerFaceColor',KLASSEN_FARBEN(ik,:),'MarkerSize',8,'DisplayName',safe_label(kl));
        end
        xline(dt*1000,'r--','LineWidth',2,'DisplayName','Echtzeitgrenze');
        xlabel('[Berechnungszeit] in ms'); ylabel('[Avg RMSE]');
        title(sprintf('Effizienz: Guete vs. Rechenaufwand  (%d Hz)',rate_hz));
        legend('Location','northeastoutside','FontSize',7); set(gca,'XScale','log');
        save_all(fig,legDir,sprintf('effizienz_scatter_%s',suffix),do_save,do_close);
    end
    
    % L09 Paarvergleiche
    if height(T_pairs)>0
        fig=figure('Position',[50 50 1400 600],'Visible',plot_visible);
        pd=[T_pairs.Delta_pct_vx,T_pairs.Delta_pct_vy,T_pairs.Delta_pct_omega];
        bp=bar(pd,'grouped'); for j=1:3, bp(j).FaceColor=COLORS_BAR(j,:); end
        set(gca,'XTickLabel',cellfun(@(x)strrep(x,'_','\_'),T_pairs.Paar,'UniformOutput',false),'XTickLabelRotation',30,'FontSize',7);
        ylabel('[\Delta RMSE] in %'); grid on; hold on; yline(0,'k-','LineWidth',1);
        title(sprintf('Paarvergleiche @ 2.0 s  (%d Hz)',rate_hz));
        legend({'[v_x]','[v_y]','[\omega]'},'Location','northeastoutside');
        save_all(fig,legDir,sprintf('paarvergleiche_%s',suffix),do_save,do_close);
    end
    
    % L10 FDE Bar
    if height(T_fde)>0
        f2s=T_fde(T_fde.t_s==2.0,:);
        if height(f2s)>0
            f2s=sortrows(f2s,'FDE','ascend');
            fig=figure('Position',[50 50 1000 500],'Visible',plot_visible);
            cf=categorical(cellfun(@(x)strrep(x,'_','\_'),f2s.Modell,'UniformOutput',false),...
                cellfun(@(x)strrep(x,'_','\_'),f2s.Modell,'UniformOutput',false),'Ordinal',true);
            barh(cf,f2s.FDE); xlabel('[FDE] in m');
            title(sprintf('FDE @ 2.0 s  (%d Hz)',rate_hz)); grid on;
            save_all(fig,legDir,sprintf('fde_bar_2s_%s',suffix),do_save,do_close);
        end
    end
    
    % Messung vs Pred (je Klasse einzeln)
    fprintf('  raw_smooth per class...\n');
    for iS=1:numel(states_pri)
        st=states_pri(iS); fnf=fmap.(st);
        kmax_p=N-horizon-1; kkp=(1:kmax_p)'; idp=kkp+horizon;
        tp=(idp-1)*dt; mp_v=get_meas(D,st,idp);
        for ik=1:numel(KLASSEN_NAMEN)
            bm=best_pc.(KLASSEN_NAMEN{ik});
            if isempty(bm)||~isfield(model_files,bm), continue; end
            mf=model_files.(bm); t2=load(mf.file,mf.var_R); R2=t2.(mf.var_R);
            if ~isfield(R2,fnf), clear R2 t2; continue; end
            kmr=min(kmax_p,size(R2.(fnf),1));
            pp=R2.(fnf)(1:kmr,horizon); tpr=((1:kmr)'+horizon-1)*dt;
            fig=figure('Position',[100 100 1100 420],'Visible',plot_visible); hold on; grid on;
            plot(tp,mp_v,'k-','LineWidth',1.3,'DisplayName','Messung');
            plot(tpr,pp,'r--','LineWidth',1.1,'DisplayName',safe_label(bm));
            xlabel('[t] in s'); ylabel(sprintf('[%s] in %s',tex_state(st),units.(st)));
            title(sprintf('%s @ 2 s: %s  (%d Hz)',safe_label(bm),tex_state(st),rate_hz),'Interpreter','tex');
            legend('Location','northeastoutside','FontSize',8);
            save_all(fig,legDir,sprintf('meas_vs_pred_%s_%s_%s',fn_state.(st),lower(strrep(KLASSEN_NAMEN{ik},'_','')),suffix),do_save,do_close);
            clear R2 t2;
        end
    end
    
    fprintf('=== Rate %d Hz fertig ===\n',rate_hz);
end


%  Cross-Rate-Vergleich: liest die CSVs aller Raten und erzeugt
%  Vergleichs-Plots C.22-C.24 + Kopien nach Kap_6_Plots.
%  Cross-rate comparison: reads CSVs from all rates and produces
%  comparison plots C.22-C.24 + copies into Kap_6_Plots.
%% ################################################################
%  CROSS-RATE VERGLEICH (C.22–C.24 + Kap 6.6)
%% ################################################################
function run_cross_rate(results_root, do_save, plot_visible, do_close, KLASSEN_NAMEN, KLASSEN_FARBEN)
    rates=[32,64,128,256];
    out_dir=fullfile(results_root,'data','img','vergleiche');
    kap6Dir=fullfile(results_root,'data','img','Kap_6_Plots');
    if ~exist(out_dir,'dir'); mkdir(out_dir); end
    if ~exist(kap6Dir,'dir'); mkdir(kap6Dir); end
    
    all_evals={}; all_tims={}; all_rs={}; all_ranks={};
    for iR=1:numel(rates)
        cd_r=fullfile(results_root,sprintf('Phase4_%03dHz',rates(iR)));
        mf=fullfile(cd_r,'Metriken_Alle.csv');
        if ~exist(mf,'file'), fprintf('  [SKIP] %dHz\n',rates(iR)); continue; end
        fprintf('  Lade %dHz...\n',rates(iR));
        T=readtable(mf); T.Rate_Hz=repmat(rates(iR),height(T),1); all_evals{end+1}=T;
        tf=fullfile(cd_r,'Timing.csv');
        if exist(tf,'file'), Tt=readtable(tf); Tt.Rate_Hz=repmat(rates(iR),height(Tt),1); all_tims{end+1}=Tt; end %#ok<AGROW>
        rf=fullfile(cd_r,'RawVsSmooth.csv');
        if exist(rf,'file'), Tr=readtable(rf); Tr.Rate_Hz=repmat(rates(iR),height(Tr),1); all_rs{end+1}=Tr; end %#ok<AGROW>
        rk=fullfile(cd_r,'Ranking.csv');
        if exist(rk,'file'), Trk=readtable(rk); Trk.Rate_Hz=repmat(rates(iR),height(Trk),1); all_ranks{end+1}=Trk; end %#ok<AGROW>
    end
    if isempty(all_evals), fprintf('  Keine Daten!\n'); return; end
    T_all=vertcat(all_evals{:}); avr=unique(T_all.Rate_Hz);
    
    states=["v_x","v_y","omega"]; fnm=struct('v_x','vx','v_y','vy','omega','r');
    unt=struct('v_x','m/s','v_y','m/s','omega','rad/s');
    
    % --- C.23 (= Abb 6.6): RMSE per state ueber Abtastraten ---
    fprintf('  rmse per state...\n');
    for iS=1:numel(states)
        st=states(iS);
        fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik}; v=nan(numel(avr),1);
            for ir=1:numel(avr)
                mk=strcmp(T_all.Klasse,kl)&strcmp(T_all.State,st)&T_all.Rate_Hz==avr(ir)&T_all.t_s==2.0;
                if any(mk), v(ir)=mean(T_all.RMSE(mk),'omitnan'); end
            end
            plot(avr,v,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
        end
        xlabel('[Abtastrate] in Hz'); ylabel(sprintf('RMSE(%s) in %s',tex_state(st),unt.(st)));
        title(sprintf('RMSE(%s) vs. Abtastrate @ 2 s',tex_state(st)));
        legend('Location','northeastoutside','FontSize',8); set(gca,'XTick',avr);
        save_all(fig,out_dir,sprintf('rmse_%s_abtastraten',fnm.(st)),do_save,do_close);
        % Kap 6.6 Kopie
        save_kap6(out_dir,sprintf('rmse_%s_abtastraten',fnm.(st)),kap6Dir,sprintf('abtastraten_%s',fnm.(st)));
    end
    
    % --- Avg RMSE ueber Abtastraten ---
    fprintf('  avg_rmse...\n');
    fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
    for ik=1:numel(KLASSEN_NAMEN)
        kl=KLASSEN_NAMEN{ik}; v=nan(numel(avr),1);
        for ir=1:numel(avr)
            mk=strcmp(T_all.Klasse,kl)&T_all.Rate_Hz==avr(ir)&T_all.t_s==2.0&T_all.Is_Primary;
            if any(mk), v(ir)=mean(T_all.RMSE(mk),'omitnan'); end
        end
        plot(avr,v,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
    end
    xlabel('[Abtastrate] in Hz'); ylabel('[Avg RMSE]');
    title('Klassengemittelte Avg. RMSE vs. Abtastrate @ 2 s');
    legend('Location','northeastoutside','FontSize',8); set(gca,'XTick',avr);
    save_all(fig,out_dir,'avg_rmse_abtastraten',do_save,do_close);
    
    % --- C.22: Avg_RMSE bestes Modell je Klasse ueber Abtastraten ---
    if ~isempty(all_ranks)
        fprintf('  C.22: bestes Modell je Klasse...\n');
        T_rk=vertcat(all_ranks{:});
        fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik}; v=nan(numel(avr),1);
            for ir=1:numel(avr)
                mk=strcmp(T_rk.Klasse,kl)&T_rk.Rate_Hz==avr(ir);
                if any(mk), v(ir)=min(T_rk.Avg_RMSE(mk)); end
            end
            plot(avr,v,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
        end
        xlabel('[Abtastrate] in Hz'); ylabel('[Avg RMSE]');
        title('Bestes Modell je Klasse: Avg RMSE vs. Abtastrate @ 2 s');
        legend('Location','northeastoutside','FontSize',8); set(gca,'XTick',avr);
        save_all(fig,out_dir,'avg_rmse_best_per_class_abtastraten',do_save,do_close);
    end
    
    % --- C.24a: Rechenzeit ueber Abtastraten ---
    if ~isempty(all_tims)
        fprintf('  rechenzeit...\n');
        T_tim=vertcat(all_tims{:});
        fig=figure('Position',[100 100 1000 500],'Visible',plot_visible); hold on; grid on;
        for ik=1:numel(KLASSEN_NAMEN)
            kl=KLASSEN_NAMEN{ik}; v=nan(numel(avr),1);
            for ir=1:numel(avr)
                mk=strcmp(T_tim.Klasse,kl)&T_tim.Rate_Hz==avr(ir);
                if any(mk), v(ir)=mean(T_tim.avg_ms(mk),'omitnan'); end
            end
            plot(avr,v,'-o','Color',KLASSEN_FARBEN(ik,:),'LineWidth',1.5,'MarkerSize',7,'DisplayName',safe_label(kl));
        end
        plot(avr,1000./avr,'r--','LineWidth',2,'DisplayName','Echtzeitgrenze');
        xlabel('[Abtastrate] in Hz'); ylabel('[Berechnungszeit] in ms');
        title('Berechnungszeit vs. Abtastrate');
        legend('Location','northeastoutside','FontSize',8); set(gca,'XTick',avr,'YScale','log');
        save_all(fig,out_dir,'rechenzeit_abtastraten',do_save,do_close);
    end
    
    % --- C.24b: Raw/Smooth Delta ueber Abtastraten ---
    if ~isempty(all_rs)
        fprintf('  raw_smooth_delta...\n');
        T_rs=vertcat(all_rs{:});
        fig=figure('Position',[100 100 950 480],'Visible',plot_visible); hold on; grid on;
        avg_pr=nan(numel(avr),1);
        for ir=1:numel(avr)
            mk=T_rs.Rate_Hz==avr(ir);
            if any(mk)&&ismember('Delta_pct_vx',T_rs.Properties.VariableNames)
                d=[T_rs.Delta_pct_vx(mk),T_rs.Delta_pct_vy(mk),T_rs.Delta_pct_omega(mk)];
                avg_pr(ir)=mean(d(:),'omitnan');
            end
        end
        plot(avr,avg_pr,'-o','Color',[.2 .4 .8],'LineWidth',1.5,'MarkerSize',8);
        yline(0,'k--','LineWidth',1);
        xlabel('[Abtastrate] in Hz'); ylabel('[\Delta RMSE] in %');
        title('Raw vs. Smooth: Mittlere \Delta RMSE vs. Abtastrate');
        set(gca,'XTick',avr);
        save_all(fig,out_dir,'raw_smooth_delta_abtastraten',do_save,do_close);
    end
    
    fprintf('=== CROSS-RATE FERTIG -> %s ===\n',out_dir);
end


%  Gemeinsame Hilfsfunktionen / shared helper functions
%  - get_meas: Messwerte eines Zustands an gegebenen Indizes
%  - tex_state / safe_label: Labels fuer Plot-Titel und Legenden
%  - assign_model_classes: Modelle den 5 Klassen zuordnen
%  - find_best_per_class: bestes Modell je Klasse im Ranking
%  - sort_models_for_bar: stabile Reihenfolge fuer gruppierte Balken
%  - build_raw_vs_smooth_table: delta-Tabelle raw vs. smo
%  - build_pairwise_table: paarweise Modellvergleiche
%  - save_all: speichert je Plot PDF/PNG/SVG, mit und ohne Legende
%  - save_kap6: kopiert erzeugte Dateien in Kap_6_Plots mit neuem Namen
%% ################################################################
%  HILFSFUNKTIONEN
%% ################################################################
function m=get_meas(D,st,idx)
    switch st
        case "v_x",m=D.vx(idx); case "v_y",m=D.vy(idx); case "omega",m=D.r(idx);
        case "psi",m=D.psi(idx); case "x",m=D.x(idx); case "y",m=D.y(idx);
        otherwise,m=zeros(numel(idx),1);
    end
end
function s=tex_state(st)
    switch st, case "v_x",s='v_x'; case "v_y",s='v_y'; case "omega",s='\omega'; otherwise,s=char(st); end
end
function s=safe_label(name), s=strrep(name,'_','\_'); end

function cm=assign_model_classes(mn)
    cm=struct();
    for i=1:numel(mn), m=mn{i};
        if strcmp(m,'STM')||strcmp(m,'DTM'), cm.(m)='Physik';
        elseif contains(m,'AIOnly'), if contains(m,'_smo'), cm.(m)='AI_smo'; else, cm.(m)='AI_raw'; end
        elseif contains(m,'_smo'), cm.(m)='Hybrid_smo';
        elseif contains(m,'_raw'), cm.(m)='Hybrid_raw';
        else, cm.(m)='Sonstige'; end
    end
end

function best=find_best_per_class(T_rank,klassen)
    best=struct();
    for ik=1:numel(klassen), kl=klassen{ik}; mk=strcmp(T_rank.Klasse,kl);
        if any(mk), sub=T_rank(mk,:); sub=sortrows(sub,'Avg_RMSE'); best.(kl)=sub.Modell{1}; else, best.(kl)=''; end
    end
end

function [sorted_mn,short_labels,group_bounds,group_labels]=sort_models_for_bar(mn,class_map)
    go={'Physik','AI_raw','AI_smo','Hybrid_raw','Hybrid_smo'};
    gd={'Physikalisch','Datengetr. raw','Datengetr. smo','Hybrid raw','Hybrid smo'};
    sorted_mn={}; short_labels={}; group_bounds={}; group_labels={}; pos=0;
    for ig=1:numel(go)
        mem={}; for im=1:numel(mn), if strcmp(class_map.(mn{im}),go{ig}), mem{end+1}=mn{im}; end, end 
        if isempty(mem), continue; end
        mem=sort(mem); is=pos+1;
        for im=1:numel(mem), pos=pos+1; sorted_mn{pos}=mem{im}; short_labels{pos}=make_short_label(mem{im},go{ig}); end
        group_bounds{end+1}=is:pos; group_labels{end+1}=gd{ig}; 
    end
end
function s=make_short_label(name,klasse)
    switch klasse
        case 'Physik', s=name;
        case {'AI_raw','AI_smo'}, s=strrep(strrep(strrep(name,'AIOnly_',''),'_raw',''),'_smo','');
        case {'Hybrid_raw','Hybrid_smo'}, s=strrep(strrep(strrep(name,'_raw',''),'_smo',''),'_','-');
        otherwise, s=name;
    end
end

function T=build_raw_vs_smooth_table(T_eval,states_pri)
    rows={}; models=unique(T_eval.Modell,'stable'); rm=models(contains(models,'_raw'));
    for i=1:numel(rm), rn=rm{i}; sn=strrep(rn,'_raw','_smo');
        if ~any(strcmp(models,sn)), continue; end
        d=nan(1,3); rr=nan(1,3); rs=nan(1,3);
        for j=1:numel(states_pri)
            mr=strcmp(T_eval.Modell,rn)&strcmp(T_eval.State,states_pri(j))&T_eval.t_s==2.0;
            ms=strcmp(T_eval.Modell,sn)&strcmp(T_eval.State,states_pri(j))&T_eval.t_s==2.0;
            if any(mr)&&any(ms), rr(j)=T_eval.RMSE(mr); rs(j)=T_eval.RMSE(ms); d(j)=100*(rs(j)-rr(j))/rr(j); end
        end
        rows(end+1,:)={strrep(rn,'_raw',''),rr(1),rs(1),d(1),rr(2),rs(2),d(2),rr(3),rs(3),d(3)};
    end
    if ~isempty(rows), T=cell2table(rows,'VariableNames',{'Paar','RMSE_raw_vx','RMSE_smo_vx','Delta_pct_vx','RMSE_raw_vy','RMSE_smo_vy','Delta_pct_vy','RMSE_raw_omega','RMSE_smo_omega','Delta_pct_omega'});
    else, T=table(); end
end

function T=build_pairwise_table(T_eval,mn,states_pri)
    nn={'GRU','LSTM','NARX'}; rows={};
    for iN=1:numel(nn), n=nn{iN};
        ap(sprintf('STM vs STM_%s_raw',n),'STM',sprintf('STM_%s_raw',n));
        ap(sprintf('STM_%s_raw vs DTM',n),sprintf('STM_%s_raw',n),'DTM');
        ap(sprintf('STM_%s_raw vs AIOnly_%s_raw',n,n),sprintf('STM_%s_raw',n),sprintf('AIOnly_%s_raw',n));
        ap(sprintf('DTM_%s_raw vs DTM_%s_smo',n,n),sprintf('DTM_%s_raw',n),sprintf('DTM_%s_smo',n));
    end
    if ~isempty(rows), T=cell2table(rows,'VariableNames',{'Paar','Modell_A','Modell_B','RMSE_A_vx','RMSE_B_vx','Delta_pct_vx','RMSE_A_vy','RMSE_B_vy','Delta_pct_vy','RMSE_A_omega','RMSE_B_omega','Delta_pct_omega'});
    else, T=table(); end
    function ap(label,na,nb)
        if ~any(strcmp(mn,na))||~any(strcmp(mn,nb)), return; end
        d=nan(1,3); ra=nan(1,3); rb=nan(1,3);
        for js=1:numel(states_pri)
            ma=strcmp(T_eval.Modell,na)&strcmp(T_eval.State,states_pri(js))&T_eval.t_s==2.0;
            mb=strcmp(T_eval.Modell,nb)&strcmp(T_eval.State,states_pri(js))&T_eval.t_s==2.0;
            if any(ma)&&any(mb), ra(js)=T_eval.RMSE(ma); rb(js)=T_eval.RMSE(mb); d(js)=100*(rb(js)-ra(js))/ra(js); end
        end
        rows(end+1,:)={label,na,nb,ra(1),rb(1),d(1),ra(2),rb(2),d(2),ra(3),rb(3),d(3)};
    end
end

%  save_all: speichert MIT und OHNE Legende als PDF/PNG(300dpi)/SVG.
%  save_all: exports each figure WITH and WITHOUT legend as PDF/PNG/SVG.
function save_all(fig,dir,name,do_save,do_close)
    if ~do_save, if do_close, close(fig); end, return; end
    % MIT Legende
    try exportgraphics(fig,fullfile(dir,[name '_legende.pdf']),'ContentType','vector'); catch, print(fig,fullfile(dir,[name '_legende']),'-dpdf'); end
    try exportgraphics(fig,fullfile(dir,[name '_legende.png']),'Resolution',300); catch, print(fig,fullfile(dir,[name '_legende']),'-dpng','-r300'); end
    try saveas(fig,fullfile(dir,[name '_legende.svg'])); catch, end
    % OHNE Legende
    lg=findobj(fig,'Type','Legend');
    for iL=1:numel(lg), lg(iL).Visible='off'; end
    try exportgraphics(fig,fullfile(dir,[name '.pdf']),'ContentType','vector'); catch, print(fig,fullfile(dir,name),'-dpdf'); end
    try exportgraphics(fig,fullfile(dir,[name '.png']),'Resolution',300); catch, print(fig,fullfile(dir,name),'-dpng','-r300'); end
    try saveas(fig,fullfile(dir,[name '.svg'])); catch, end
    for iL=1:numel(lg), lg(iL).Visible='on'; end
    if do_close, close(fig); end
end

%  save_kap6: dupliziert alle 6 Ausgaben von save_all nach Kap_6_Plots.
%  save_kap6: duplicates all 6 outputs of save_all into Kap_6_Plots.
function save_kap6(src_dir, src_name, kap6Dir, kap6_name)
    % Kopiert die erzeugten Dateien mit neuem Namen in Kap_6_Plots
    exts = {'.png','_legende.png','.pdf','_legende.pdf','.svg','_legende.svg'};
    for ie=1:numel(exts)
        src = fullfile(src_dir, [src_name exts{ie}]);
        dst = fullfile(kap6Dir, [kap6_name exts{ie}]);
        if exist(src,'file'), copyfile(src, dst); end
    end
end
