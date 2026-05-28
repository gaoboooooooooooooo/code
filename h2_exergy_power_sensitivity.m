%% 用 MATLAB 调用 Aspen Plus：固定电解槽温度/压力下系统输入功率对系统㶲效率的敏感性分析

%% 保持 Aspen 实例常驻 + 保持 current_guess 的值每次更新为最后值
% 注意：MATLAB 脚本里不支持 persistent，这里改为 base workspace 变量缓存
if evalin('base', "exist('Aspen','var')")
    Aspen = evalin('base', 'Aspen');
else
    Aspen = actxserver('Apwn.Document.40.0');
    Aspen.invoke('InitFromArchive2', 'H:\BaiduSyncdisk\文章\待完成\4英文（海上氢-氨-醇联产系统）\模型\Ploygeneration system.apw');
    Aspen.visible = 1;
    Aspen.SuppressDialogs = 1;
    pause(5);
    assignin('base', 'Aspen', Aspen);

    current_guess_history = struct('last_guess', 1.0);
    assignin('base', 'current_guess_history', current_guess_history);
end

if evalin('base', "exist('current_guess_history','var')")
    current_guess_history = evalin('base', 'current_guess_history');
else
    current_guess_history = struct('last_guess', 1.0);
    assignin('base', 'current_guess_history', current_guess_history);
end

%% 固定参数
P_grid = linspace(60000, 300000, 15);   % kW, 系统输入功率
T_H2 = 80;   % ℃, 电解槽运行温度（固定）
p_H2 = 20;   % bar, 电解槽运行压力（固定）

eta_ex_vec = nan(numel(P_grid), 1);
rows = numel(P_grid);
contour_long = nan(rows, 7); % [P_system, eta_ex, J, Flow_H2_mole, power_COM1, power_Pump1, power_total]

%% 常数
T0 = 298.15;
exergy_H2_0 = 236100.0;
exergy_CH3OH_0 = 715000.0;
exergy_NH3_0 = 337900.0;

% 稳定性参数（降低 MATLAB-Aspen COM 中断概率）
max_run_wait = 600;      % 单次 Run2 最长等待时间(s)
node_check_retry = 10;   % 关键节点读取重试次数
node_check_pause = 5.0;  % 关键节点读取重试间隔(s)

% 计算批次控制（每 15 组重启 Aspen，崩溃后自动续算）
restart_every_cases = 15;
start_case = 1;
max_retry_per_case = 100;  % 单个工况最大重试次数，确保尽可能不出现 NaN

%% 循环扫描
for k = 1:numel(P_grid)
    if k < start_case
        continue;
    end
    case_failed = false;
    case_done = false;
    retry_count = 0;

    while ~case_done
        retry_count = retry_count + 1;
        if retry_count > max_retry_per_case
            error('Case %d 超过最大重试次数 %d，请检查模型可行性。', k, max_retry_per_case);
        end

        try
    if k > 1 && mod(k - 1, restart_every_cases) == 0
        try
            Aspen.Close;
            Aspen.Quit;
        catch
        end
        Aspen = actxserver('Apwn.Document.40.0');
        Aspen.invoke('InitFromArchive2', 'H:\BaiduSyncdisk\文章\待完成\4英文（海上氢-氨-醇联产系统）\模型\Ploygeneration system.apw');
        Aspen.visible = 1;
        Aspen.SuppressDialogs = 1;
        pause(3);
        assignin('base', 'Aspen', Aspen);
    end

    t_wait = tic;
    while Aspen.Engine.IsRunning
        pause(3);
        if toc(t_wait) > max_run_wait
            error('等待 Aspen 空闲超时（Case %d）。', k);
        end
    end
    pause(3);

    %% 运行参数赋值
    % 本次敏感性对象：系统输入功率
    P_system = P_grid(k);
    power_target = P_system;

    Aspen.Application.Tree.FindNode('\Data\Blocks\COOLER2\Input\VALUE').value = T_H2;
    Aspen.Application.Tree.FindNode('\Data\Blocks\PUMP1\Input\PRES').value = p_H2;
    Aspen.Application.Tree.FindNode('\Data\Blocks\EL\Input\PRES').value = p_H2;
    Aspen.Application.Tree.FindNode('\Data\Blocks\COMP\Input\PRES').value = 50;
    Aspen.Application.Tree.FindNode('\Data\Streams\COOH2O-0\Input\TEMP\MIXED').value = 20;
    Aspen.Application.Tree.FindNode('\Data\Streams\FEEH2O-0\Input\TEMP\MIXED').value = 20;

    % MeOH 子系统固定
    T_MeOH = 250;
    p_MeOH = 50;
    Aspen.Application.Tree.FindNode('\Data\Blocks\B6\Input\REAC_TEMP').value = T_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Blocks\EH1\Input\TEMP').value = T_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Blocks\COMP5\Input\PRES').value = p_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Blocks\COMP2\Input\PRES').value = p_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Blocks\COMP3\Input\PRES').value = p_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Blocks\B10\Input\PRES').value = p_MeOH;
    Aspen.Application.Tree.FindNode('\Data\Streams\F-CO2\Input\PRES\MIXED').value = p_MeOH;

    % NH3 子系统固定
    T_NH3 = 400;
    p_NH3 = 250;
    Aspen.Application.Tree.FindNode('\Data\Flowsheeting Options\Design-Spec\DS-2\Input\EXPR2').value = T_NH3;
    Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC3\Input\PRES').value = p_NH3;
    Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC4\Input\PRES').value = p_NH3;

    %% 迭代求解（固定总功率）
    current_lower = 0.0001; current_upper = 3.0;
    max_iter = 600; tolerance = 100;
    max_error_threshold = 50000; midmax_error_threshold = 5000; min_step_size = 0.0005;
    current_guess = current_guess_history.last_guess;

    converged = false;
    for iter = 1:max_iter
        Aspen.Application.Tree.FindNode('\Data\Flowsheeting Options\Calculator\FLOW-H2\Input\FVN_INIT_VAL\J').value = current_guess;

        % F_COOL_0 = 2874.10*current_guess^2 + 2294.63*current_guess + 3102.58;  % 0.4 kg/s
        % F_COOL_0 = 2639.3189*current_guess^2 + 2458.2043*current_guess + 3845.4334;  % 0.5 kg/s
        F_COOL_0 = 2729.6182*current_guess^2 + 2249.7420*current_guess + 4949.6904;  % 0.6 kg/s
        % F_COOL_0 = 2568.3695*current_guess^2 + 2680.4696*current_guess + 5656.7595;  % 0.7 kg/s
        Aspen.Application.Tree.FindNode('\Data\Streams\COOH2O-0\Input\FLOW\MIXED\H2O').value = F_COOL_0;
        pause(2)
        Run2(Aspen.Engine);
        t_run = tic;
        while Aspen.Engine.IsRunning
            pause(3);
            if toc(t_run) > max_run_wait
                error('Run2 超时（迭代阶段，Case %d, iter %d）。', k, iter);
            end
        end
        node_ready = false;
        for rr = 1:node_check_retry
            try
                test_val = Aspen.Application.Tree.FindNode('\Data\Streams\P-EL\Output\QCALC').value;
                if isfinite(test_val)
                    node_ready = true;
                    break;
                end
            catch
            end
            pause(node_check_pause);
        end
        if ~node_ready
            error('关键节点读取失败（Case %d, iter %d）。', k, iter);
        end

        power_El = Aspen.Application.Tree.FindNode('\Data\Streams\P-EL\Output\QCALC').value;
        power_COM1 = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP\Output\IND_POWER').value / 1000;
        power_Pump1 = Aspen.Application.Tree.FindNode('\Data\Blocks\PUMP1\Output\ELEC_POWER').value;
        power_Pump2 = Aspen.Application.Tree.FindNode('\Data\Blocks\PUMP2\Output\ELEC_POWER').value;
        power_OR = Aspen.Application.Tree.FindNode('\Data\Flowsheeting Options\Calculator\P-OR\Output\WRITE_VAL\3').value;
        power_total_H2subsystem = power_El + power_COM1 + power_Pump1 + power_Pump2 + power_OR;

        power_EH1 = Aspen.Application.Tree.FindNode('\Data\Blocks\EH1\Output\QNET').value;
        power_COMP2 = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP2\Output\WNET').value / 1000;
        power_COMP3_MeOH = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP3\Output\WNET').value /1000;
        power_COMP4_MeOH = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP4\Output\WNET').value /1000;
        Power_COMPin_MeOH = Aspen.Application.Tree.FindNode('\Data\Blocks\B10\Output\WNET').value/1000;
        power_total_CH3OHsubsystem = power_EH1 + power_COMP2 + power_COMP3_MeOH + power_COMP4_MeOH + Power_COMPin_MeOH;

        power_QGEN = Aspen.Application.Tree.FindNode('\Data\Blocks\RE-REACT\Output\QNET').value;
        power_FAN = Aspen.Application.Tree.FindNode('\Data\Blocks\FAN\Output\WNET').value/1000;
        power_COMP5 = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP5\Output\WNET').value/1000;
        power_total_DACsubsystem = power_QGEN + power_FAN + power_COMP5;

        power_MSC1 = Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC1\Output\WNET').value/1000;
        power_MSC2 = Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC2\Output\WNET').value/1000;
        power_total_CASUsubsystem = power_MSC1 + power_MSC2;

        power_MSC3 = Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC3\Output\WNET').value/1000;
        power_COMP3_NH3 = Aspen.Application.Tree.FindNode('\Data\Blocks\A-MSC4\Output\WNET').value/1000;
        power_total_Ammoniasubsystem = power_MSC3 + power_COMP3_NH3;

        power_total = power_total_H2subsystem + power_total_CH3OHsubsystem + power_total_DACsubsystem + ...
                      power_total_CASUsubsystem + power_total_Ammoniasubsystem;
        if ~all(isfinite([power_total, power_total_H2subsystem, power_total_CH3OHsubsystem, power_total_DACsubsystem, power_total_CASUsubsystem, power_total_Ammoniasubsystem]))
            error('功率结果出现 NaN/Inf（Case %d, iter %d）。', k, iter);
        end
        fprintf('Power monitor | Total=%.3f | H2=%.3f | CH3OH=%.3f | DAC=%.3f | CASU=%.3f | NH3=%.3f kW\n', ...
            power_total, power_total_H2subsystem, power_total_CH3OHsubsystem, power_total_DACsubsystem, power_total_CASUsubsystem, power_total_Ammoniasubsystem);

        error = power_total - power_target;
        if abs(error) <= tolerance
            converged = true;
            break;
        end

        if abs(error) > max_error_threshold
            step_size = 0.05;
        elseif abs(error) > midmax_error_threshold
            step_size = 0.02;
        else
            step_size = min_step_size;
        end

        if error > 0
            delta_J = step_size;
        else
            delta_J = -step_size;
        end
        current_guess = current_guess - delta_J;
        current_guess = max(min(current_guess, current_upper), current_lower);
    end
    pause(2)
    current_guess_history.last_guess = current_guess;
    assignin('base', 'current_guess_history', current_guess_history);

    if ~converged
        warning('Case %d 未在 %d 次迭代内满足功率误差阈值，当前误差=%.3f kW。', k, max_iter, error);
    end

    %% 计算本工况产物㶲
    J = current_guess;
    while Aspen.Engine.IsRunning
        pause(3);
    end
    pause(3);
    Aspen.Application.Tree.FindNode('\Data\Flowsheeting Options\Calculator\FLOW-H2\Input\FVN_INIT_VAL\J').value = J;
    F_COOL_0 = 2729.6182*current_guess^2 + 2249.7420*current_guess + 4949.6904;
    Aspen.Application.Tree.FindNode('\Data\Streams\COOH2O-0\Input\FLOW\MIXED\H2O').value = F_COOL_0;

    Run2(Aspen.Engine);
    t_run2 = tic;
    while Aspen.Engine.IsRunning
        pause(3);
        if toc(t_run2) > max_run_wait
            error('Run2 超时（产物㶲阶段，Case %d）。', k);
        end
    end

    Flow_H2_mole = Aspen.Application.Tree.FindNode('\Data\Streams\H2-6\Output\MOLEFLMX\MIXED').value;
    Flow_H2_mole_MeOH = Aspen.Application.Tree.FindNode('\Data\Streams\F-H2\Output\MOLEFLMX\MIXED').value;
    Flow_H2_mole_NH3 = Aspen.Application.Tree.FindNode('\Data\Streams\A-H2-1\Output\MOLEFLMX\MIXED').value;
    Flow_netH2_mole = Flow_H2_mole - Flow_H2_mole_MeOH - Flow_H2_mole_NH3;

    h_H2 = Aspen.Application.Tree.FindNode('\Data\Streams\H2-6\Output\HMX\MIXED').value;
    s_H2 = Aspen.Application.Tree.FindNode('\Data\Streams\H2-6\Output\SMX\MIXED').value;
    h_H2_0 = Aspen.Application.Tree.FindNode('\Data\Streams\H2-ST\Output\HMX\MIXED').value;
    s_H2_0 = Aspen.Application.Tree.FindNode('\Data\Streams\H2-ST\Output\SMX\MIXED').value;
    exergy_out_H2 = (Flow_netH2_mole*((h_H2-h_H2_0)-T0*(s_H2-s_H2_0)) + Flow_netH2_mole*exergy_H2_0) / 1000;

    Flow_CH3OH_mole = Aspen.Application.Tree.FindNode('\Data\Streams\S36\Output\MOLEFLOW\MIXED\CH3OH').value;
    h_CH3OH = Aspen.Application.Tree.FindNode('\Data\Streams\S36\Output\HMX\MIXED').value;
    s_CH3OH = Aspen.Application.Tree.FindNode('\Data\Streams\S36\Output\SMX\MIXED').value;
    h_CH3OH_0 = Aspen.Application.Tree.FindNode('\Data\Streams\CH3OH-ST\Output\HMX\MIXED').value;
    s_CH3OH_0 = Aspen.Application.Tree.FindNode('\Data\Streams\CH3OH-ST\Output\SMX\MIXED').value;
    exergy_out_CH3OH = (Flow_CH3OH_mole*((h_CH3OH-h_CH3OH_0)-T0*(s_CH3OH-s_CH3OH_0)) + Flow_CH3OH_mole*exergy_CH3OH_0) / 1000;

    Flow_NH3_mole = Aspen.Application.Tree.FindNode('\Data\Streams\A-NH3-2\Output\MOLEFLOW\MIXED\NH3').value;
    h_NH3 = Aspen.Application.Tree.FindNode('\Data\Streams\A-NH3-2\Output\HMX\MIXED').value;
    s_NH3 = Aspen.Application.Tree.FindNode('\Data\Streams\A-NH3-2\Output\SMX\MIXED').value;
    h_NH3_0 = Aspen.Application.Tree.FindNode('\Data\Streams\NH3-ST\Output\HMX\MIXED').value;
    s_NH3_0 = Aspen.Application.Tree.FindNode('\Data\Streams\NH3-ST\Output\SMX\MIXED').value;
    exergy_out_NH3 = (Flow_NH3_mole*((h_NH3-h_NH3_0)-T0*(s_NH3-s_NH3_0)) + Flow_NH3_mole*exergy_NH3_0) / 1000;

    eta_ex_hours = (exergy_out_H2 + exergy_out_CH3OH + exergy_out_NH3) / P_system;
    eta_ex_vec(k) = eta_ex_hours;

    % 采集运行过程中的关键数据（电流密度J,氢气产量Flow_H2_mole,氢气压缩机耗功，）
    power_COM1 = Aspen.Application.Tree.FindNode('\Data\Blocks\COMP\Output\IND_POWER').value / 1000;  % 氢气压缩机的耗功，kW
    power_Pump1 = Aspen.Application.Tree.FindNode('\Data\Blocks\PUMP1\Output\ELEC_POWER').value; % 水泵耗功，kW

    contour_long(k, :) = [P_system, eta_ex_hours, J, Flow_H2_mole, power_COM1, power_Pump1, power_total];
    fprintf('Case %3d/%3d | P_system=%.2f kW | T_H2=%.2f ℃ | p_H2=%.2f bar | J=%.5f | Flow_H2=%.5f mol/s | P_COMP_H2=%.5f kW | P_PUMP1=%.5f kW | eta_ex=%.6f\n', ...
        k, rows, P_system, T_H2, p_H2, J, Flow_H2_mole, power_COM1, power_Pump1, eta_ex_hours);
    case_done = true;

        catch ME
            case_failed = true;
            warning('Case %d/%d 第 %d 次失败: %s', k, rows, retry_count, ME.message);
            fprintf('Case %3d/%3d | 第 %d 次失败，重启 Aspen 后重算当前 case。\n', k, rows, retry_count);
            start_case = k;
            try
                Aspen.Close;
                Aspen.Quit;
            catch
            end
            Aspen = actxserver('Apwn.Document.40.0');
            Aspen.invoke('InitFromArchive2', 'H:\BaiduSyncdisk\文章\待完成\4英文（海上氢-氨-醇联产系统）\模型\Ploygeneration system.apw');
            Aspen.visible = 1;
            Aspen.SuppressDialogs = 1;
            pause(3);
            assignin('base', 'Aspen', Aspen);
            pause(3);
        end
    end
end

%% 绘图：普通点线图
figure('Color','w');
plot(P_grid, eta_ex_vec, '-o', 'LineWidth', 1.5, 'MarkerSize', 6);
grid on;
xlabel('系统输入功率 P_{system} (kW)');
ylabel('㶲效率 \eta_{ex}');
title('固定 T_{H2}=80℃, p_{H2}=20 bar 下系统输入功率对㶲效率的影响');

%% 导出利于 Origin 作图的数据
line_data = [P_grid(:), eta_ex_vec(:)];
line_data_header = {'P_system_kW','eta_ex'};
line_data_cell = [line_data_header; num2cell(line_data)];
writecell(line_data_cell, 'h2_exergy_power_line.csv');

contour_long_header = {'P_system_kW','eta_ex','J_current_guess','Flow_H2_mol_s','P_COMP_H2_kW','P_PUMP1_kW','P_total_kW'};
contour_long_cell = [contour_long_header; num2cell(contour_long)];
writecell(contour_long_cell, 'h2_exergy_power_long.csv');

assignin('base','eta_ex_vec',eta_ex_vec);
assignin('base','P_grid',P_grid);
assignin('base','contour_long',contour_long);

disp('敏感性分析完成：已导出 h2_exergy_power_line.csv 和 h2_exergy_power_long.csv');

% Aspen.Close;
% Aspen.Quit;
