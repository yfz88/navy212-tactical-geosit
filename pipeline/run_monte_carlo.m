function run_monte_carlo(N_mc, Nbeams_run, test_name, optimize_ssp)
    % RUN_MONTE_CARLO  Runs N_mc Bellhop simulations with Mode-1 internal-wave SSP perturbations.
    %
    % Profiles: 'Test1' (20m HYCOM), 'Test2' (Munk), 'Test3' (100m HYCOM), 'Test1_all' (raw 101 pts).
    % Usage:    run_monte_carlo() | run_monte_carlo('Test3') | run_monte_carlo(20, 1500, 'Test1', true)
    % Outputs:  Outputs/Case_<N>/MonteCarlo_Results[_<N>].mat and Test_MC_*.shd.mat
    % Next:     run_workflow('display', results_file)

    %% 1. Parse inputs & resolve paths
    if nargin >= 1 && (ischar(N_mc) || isstring(N_mc))
        if nargin >= 2 && islogical(Nbeams_run)
            optimize_ssp = Nbeams_run;
        end
        test_name = char(N_mc);
        N_mc = 20;
        Nbeams_run = 1500;
    end

    if nargin < 1 || isempty(N_mc)
        N_mc = 20;
    end
    if nargin < 2 || isempty(Nbeams_run)
        Nbeams_run = 1500; % Production standard
    end
    if nargin < 3 || isempty(test_name)
        test_name = 'Test1';
    end

    test_str = lower(strtrim(char(test_name)));
    is_raw = contains(test_str, 'all') || contains(test_str, 'raw') || contains(test_str, 'unopt');

    test_num_tok = regexp(test_str, '(?:test\s*)?(\d+)', 'tokens', 'once');
    if ~isempty(test_num_tok)
        test_num       = test_num_tok{1};
        base_test      = ['Test', test_num];
        version_suffix = ['_', test_num];
    else
        base_test      = 'Test1';
        version_suffix = '_1';
    end

    if strcmp(base_test, 'Test2')
        optimize_ssp = false; % Test2 is already uniformly spaced at 35m
        mode_label   = 'Test2 (Munk Canonical Profile - Uniform 35m Spacing)';
    elseif strcmp(base_test, 'Test3')
        if is_raw
            optimize_ssp = false;
            mode_label   = 'Test3 (HYCOM North Atlantic 100m Source - ALL 101 Raw Points, Unoptimized)';
        else
            if nargin < 4 || isempty(optimize_ssp)
                optimize_ssp = true; % Default: optimal decimation for Test3 HYCOM
            end
            if optimize_ssp
                mode_label = 'Test3 (HYCOM North Atlantic 100m Source - OPTIMIZED: Decimated Mixed Layer)';
            else
                mode_label = 'Test3 (HYCOM North Atlantic 100m Source - ALL 101 Raw Points, Unoptimized)';
            end
        end
    else
        if is_raw
            optimize_ssp = false;
            mode_label   = sprintf('%s (HYCOM North Atlantic - ALL 101 Raw Points, Unoptimized)', base_test);
        else
            if nargin < 4 || isempty(optimize_ssp)
                optimize_ssp = true; % Default: optimal decimation for HYCOM profiles
            end
            if optimize_ssp
                mode_label = sprintf('%s (HYCOM North Atlantic - OPTIMIZED: Decimated Mixed Layer)', base_test);
            else
                mode_label = sprintf('%s (HYCOM North Atlantic - ALL 101 Raw Points, Unoptimized)', base_test);
            end
        end
    end

    script_dir  = fileparts(mfilename('fullpath'));
    repo_root   = fileparts(script_dir);
    bellhop_dir = fullfile(repo_root, 'bellhop');
    addpath(script_dir, repo_root, bellhop_dir, ...
            fullfile(bellhop_dir, 'Misc'), fullfile(bellhop_dir, 'ReadWrite'));

    indir = fullfile(repo_root, 'Inputs');

    % Output folder: Outputs/Case_<N>/
    case_tok = regexp(base_test, '(\d+)$', 'tokens', 'once');
    if ~isempty(case_tok)
        case_folder_name = ['Case_', case_tok{1}];
    else
        case_folder_name = 'Case_1';
    end
    out_root = fullfile(repo_root, 'Outputs');
    outdir = fullfile(out_root, case_folder_name);
    if exist(outdir, 'dir') ~= 7
        mkdir(outdir);
    end

    depth2plot    = 100; % Target/receiver depth for line analysis (m)
    N_depth_cells = 300; % 10m vertical grid resolution
    N_range_cells = 500; % 80m horizontal grid resolution

    %% 2. Read baseline .env file
    base_env_path = fullfile(indir, [base_test '.env']);
    if ~exist(base_env_path, 'file')
        error('Base environment file not found: %s', base_env_path);
    end
    base_env_txt = fileread(base_env_path);
    env_lines    = splitlines(base_env_txt);

    freq_hz = 3000.0;
    if length(env_lines) >= 2
        f_parsed = sscanf(strtrim(env_lines{2}), '%f', 1);
        if ~isempty(f_parsed)
            freq_hz = f_parsed(1);
        end
    end
    launch_angles = [-50.0, 20.0];
    for j = 1:length(env_lines)
        if contains(lower(env_lines{j}), 'launch angles')
            ang_parsed = sscanf(strtrim(env_lines{j}), '%f %f');
            if length(ang_parsed) >= 2
                launch_angles = ang_parsed(1:2)';
            end
            break;
        end
    end

    % Parse SSP table (lines 7 until termination token '/')
    base_z           = [];
    base_c           = [];
    ssp_line_indices = [];

    for j = 7:length(env_lines)
        t_line = strtrim(env_lines{j});
        if isempty(t_line), continue; end
        parts = sscanf(t_line, '%f %f /');
        if length(parts) == 2
            base_z           = [base_z;           parts(1)];
            base_c           = [base_c;           parts(2)];
            ssp_line_indices = [ssp_line_indices; j];
        else
            break; % First non-SSP line terminates table
        end
    end

    Nz_raw = length(base_z);

    %% 3. Mixed-layer decimation (avoids Bellhop reducestep stall on flat HYCOM surface points)
    if ~strcmp(base_test, 'Test2') && optimize_ssp
        min_spacing = 10.0; % meters
        dc_thresh   = 0.15; % m/s
        
        kept_idx = 1; % Always keep surface point (z = 0)
        last_z   = base_z(1);
        last_c   = base_c(1);
        
        for j = 2:(Nz_raw - 1)
            dz       = base_z(j) - last_z;
            dc       = abs(base_c(j) - last_c);
            cur_grad = abs(base_c(j+1) - base_c(j)) / (base_z(j+1) - base_z(j));
            
            % Keep if spacing >= 10m OR sound speed change >= 0.15 m/s OR gradient turns
            if dz >= min_spacing || dc >= dc_thresh || cur_grad >= 0.05
                kept_idx = [kept_idx; j];
                last_z   = base_z(j);
                last_c   = base_c(j);
            end
        end
        kept_idx = [kept_idx; Nz_raw]; % Always keep bottom boundary point
        
        base_z = base_z(kept_idx);
        base_c = base_c(kept_idx);
    end

    Nz = length(base_z);

    %% 4. Print run summary & preallocate
    disp('================================================================');
    disp([' MONTE CARLO SIMULATION: ', num2str(N_mc), ' iterations']);
    disp([' Profile:      ', mode_label]);
    disp([' Output Tag:   ', version_suffix, '  (MonteCarlo_Results', version_suffix, '.mat)']);
    disp([' SSP Points:   ', num2str(Nz_raw), ' raw  -->  ', num2str(Nz), ' active points']);
    disp([' Beam Count:   ', num2str(Nbeams_run), ' (Production Density: Anti-Ray Starvation)']);
    disp([' Grid Mesh:    ', num2str(N_depth_cells), ' depth x ', num2str(N_range_cells), ' range cells']);
    disp(' Interpolation: Monotone PCHIP ACS (''PFMF'')');
    disp(' Perturbation:  Holistic thermocline heave (gradient-preserving)');
    disp('================================================================');

    all_perturbed_c = zeros(Nz, N_mc);
    delta_z_all     = zeros(N_mc, 1);
    bulk_offset_all = zeros(N_mc, 1);
    TL_all          = [];
    TL_full_sum     = [];
    r_km            = [];
    z_m             = [];
    source_depth_m  = [];

    total_start = tic;

    %% 5. Monte Carlo loop (temp dir keeps Inputs/ clean)
    mc_tmp_dir  = tempname;
    mkdir(mc_tmp_dir);
    cleanup_tmp = onCleanup(@() cleanup_mc_tmpdir(mc_tmp_dir));

    for i = 1:N_mc
        iter_start = tic;
        mc_name    = sprintf('Test_MC_%d%s', i, version_suffix);

        % 5a. Copy boundary and beam pattern files from base test into temp dir
        for ext = {'.bty', '.sbp', '.trc'}
            src_file = fullfile(indir, [base_test ext{1}]);
            if exist(src_file, 'file')
                copyfile(src_file, fullfile(mc_tmp_dir, [mc_name ext{1}]));
            end
        end

        % 5b. Holistic Thermocline Heave (preserves natural physical gradients)
        delta_z_max = randn() * 8.0;   % displacement std dev: +/- 8 m
        z_core      = 200.0;            % depth of maximum heave (m)

        eta_z       = delta_z_max * (base_z / z_core) .* exp(1 - base_z / z_core);
        z_lookup    = max(0, min(max(base_z), base_z - eta_z));
        c_displaced = interp1(base_z, base_c, z_lookup, 'pchip');

        bulk_offset = randn() * 0.2;   % whole-column bulk offset std dev: +/- 0.2 m/s
        c_perturbed = c_displaced + bulk_offset;
        all_perturbed_c(:, i) = c_perturbed;
        delta_z_all(i)        = delta_z_max;
        bulk_offset_all(i)    = bulk_offset;

        % 5c. Assemble calibrated .env file
        new_header    = env_lines(1:5);
        new_header{4} = '''PFMF''           ! P-> monotone PCHIP ACS, F-> use surf Rs file, M-> dB/m, F-> Franc-Garr absorp';
        
        line6_str = sprintf(' %d 0.0 %.2f,        ! # SSP depths, depth range (m)', Nz, max(base_z));
        
        insert_lines = cell(Nz, 1);
        for j = 1:Nz
            insert_lines{j} = sprintf('  %8.2f  %8.2f  /', base_z(j), c_perturbed(j));
        end
        
        tail_lines = env_lines(ssp_line_indices(end)+1 : end);
        for j = 1:length(tail_lines)
            t_line = tail_lines{j};
            if isempty(t_line), continue; end
            if contains(t_line, '750') && contains(t_line, 'num depth cells')
                tail_lines{j} = sprintf('%d                  ! num depth cells', N_depth_cells);
            elseif contains(t_line, '1000') && contains(t_line, 'num range cells')
                tail_lines{j} = sprintf('%d                  ! num range cells', N_range_cells);
            elseif contains(t_line, '4000') && contains(t_line, 'beams')
                tail_lines{j} = strrep(t_line, '4000', num2str(Nbeams_run));
            end
        end
        
        new_env_lines = [new_header; {line6_str}; insert_lines; tail_lines];

        % Write .env file in temp dir
        fid = fopen(fullfile(mc_tmp_dir, [mc_name '.env']), 'w');
        for j = 1:length(new_env_lines)
            fprintf(fid, '%s\n', new_env_lines{j});
        end
        fclose(fid);

        % 5d. Write matching .ssp file (Nz rows) in temp dir
        fid = fopen(fullfile(mc_tmp_dir, [mc_name '.ssp']), 'w');
        fprintf(fid, '1\n0\n');
        for j = 1:Nz
            fprintf(fid, '%.2f\n', c_perturbed(j));
        end
        fclose(fid);

        % 5e. Execute Bellhop from temp dir -> save .shd.mat to outdir
        fprintf(' [Iteration %2d/%2d] (Heave = %+.1f m, Bulk = %+.2f m/s)... ', ...
            i, N_mc, delta_z_max, bulk_offset);
        bellhopM2(mc_tmp_dir, outdir, mc_name);

        % 5f. Load results immediately to free memory
        res   = load(fullfile(outdir, [mc_name '.shd.mat']), 'pressure', 'Pos');
        TL_2d = -20 * log10(squeeze(abs(res.pressure)));

        if isempty(r_km)
            r_km        = res.Pos.r.r / 1000;
            z_m         = res.Pos.r.z;
            if isfield(res.Pos, 's') && isfield(res.Pos.s, 'z') && ~isempty(res.Pos.s.z)
                source_depth_m = res.Pos.s.z(1);
            end
            TL_all      = zeros(N_mc, length(r_km));
            TL_full_sum = zeros(size(TL_2d));
        end

        IId          = find(z_m >= depth2plot, 1, 'first');
        TL_all(i, :) = TL_2d(IId, :);
        TL_full_sum  = TL_full_sum + TL_2d;

        iter_time = toc(iter_start);
        elapsed   = toc(total_start);
        remaining = (elapsed / i) * (N_mc - i);
        fprintf('Done (%5.1f s). ETA: %5.1f min\n', iter_time, remaining / 60);
    end

    %% 6. Clean up temp dir & save master results
    clear cleanup_tmp;
    cleanup_mc_tmpdir(mc_tmp_dir);
    TL_full_mean = TL_full_sum / N_mc;
    shd_pattern  = ['Test_MC_%d', version_suffix, '.shd.mat'];
    results_file = fullfile(outdir, ['MonteCarlo_Results', version_suffix, '.mat']);
    save(results_file, 'r_km', 'z_m', 'base_z', 'base_c', 'all_perturbed_c', ...
         'delta_z_all', 'bulk_offset_all', 'TL_all', 'TL_full_mean', 'depth2plot', ...
         'N_mc', 'base_test', 'test_name', 'optimize_ssp', 'source_depth_m', ...
         'freq_hz', 'launch_angles', 'version_suffix', 'shd_pattern');

    disp('================================================================');
    disp([' Monte Carlo complete in ', num2str(toc(total_start)/60, '%.1f'), ' minutes.']);
    disp([' Master results saved to: ', results_file]);
    disp([' Next: run run_workflow(''display'', ''', results_file, ''') to generate displays.']);
    disp('================================================================');
end

function cleanup_mc_tmpdir(tmp_dir)
% Removes the temporary Bellhop working directory on exit or cancellation.
    if exist(tmp_dir, 'dir') == 7
        try
            rmdir(tmp_dir, 's');
        catch
        end
    end
end
