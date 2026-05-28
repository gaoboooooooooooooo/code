function optimize_uplayer_NSGAII_ploygeneration()
clc; close all;

%% === 优化变量与边界 ===
% [C_EL:MW, C_BT:MWh, C_H2:Wkg]
nVar = 3;
lb = [160, 30, 80];
ub = [280, 110, 150];
IntCon = 1:3;

%% === 保存目录 ===
saveDir = 'H:\BaiduSyncdisk\AP interaction MATLAB\PolygenerationProduction\Two_layer_optimization\optimize_Results';
if ~exist(saveDir, 'dir')
    mkdir(saveDir);
end

%% === 日志变量 ===
evalLog = struct([]);
genLog = struct([]);
evalCounter = 0;

%% === 缓存变量 ===
cacheMap = containers.Map('KeyType','char','ValueType','any');

%% === NSGA-II 参数 ===
popSize = 80;
maxGens = 25;
opts = optimoptions('gamultiobj', ...
    'PopulationSize', popSize, ...
    'MaxGenerations', maxGens, ...
    'Display', 'iter', ...
    'PlotFcn', {@gaplotpareto}, ...
    'OutputFcn', @save_checkpoint_outputfcn, ...
    'UseVectorized', false, ...
    'UseParallel', false);

%% === 运行 NSGA-II ===
rng('default');
fprintf('Starting Upper-layer NSGA-II Optimization...\n');
tic;
[x_pareto_raw, f_pareto_raw, exitflag, output] = gamultiobj( ...
    @(x) upper_fitness(x), nVar, [], [], [], [], lb, ub, @upper_nonlcon, IntCon, opts);
elapsed = toc;

x_pareto_rounded = round(x_pareto_raw);
eta_exergy_raw = -f_pareto_raw(:,1);
LCOP_raw = f_pareto_raw(:,2);

paretoLog = repmat(struct('evalID',NaN,'C_EL',NaN,'C_BT',NaN,'C_H2',NaN, ...
    'feasible',false,'eta_exergy',NaN,'LCOP',NaN,'x1',NaN,'x2',NaN,'x3',NaN,'r1',NaN,'r2',NaN,'r3',NaN,'r4',NaN, ...
    'lower_bestProduct',NaN,'mass_Product_annual',NaN,'mass_MeOH_annual',NaN,'mass_NH3_annual',NaN,'H2_spill_annual',NaN,'cacheHit',false), size(x_pareto_rounded,1), 1);

for i = 1:size(x_pareto_rounded,1)
    x = x_pareto_rounded(i,:);
    idx = find([evalLog.C_EL]==x(1) & [evalLog.C_BT]==x(2) & [evalLog.C_H2]==x(3), 1, 'first');
    if ~isempty(idx)
        src = evalLog(idx);
        fns = fieldnames(paretoLog(i));
        for k = 1:numel(fns)
            fn = fns{k};
            if isfield(src, fn), paretoLog(i).(fn) = src.(fn); end
        end
    else
        paretoLog(i).C_EL = x(1); paretoLog(i).C_BT = x(2); paretoLog(i).C_H2 = x(3);
    end
end

% 严格复核：再次调用中层，确保 H2 约束在全年都满足
strictFeasible = false(size(x_pareto_rounded,1),1);
for i = 1:size(x_pareto_rounded,1)
    x = x_pareto_rounded(i,:);
    [~, d] = optimize_midlayer_ploygeneration(x(1), x(2), x(3));
    strictFeasible(i) = isfield(d,'feasible') && d.feasible && isfield(d,'h2_violation') && d.h2_violation <= 0;
end

feasibleMask = [paretoLog.feasible]' & strictFeasible;
paretoLog_feasible = paretoLog(feasibleMask);
x_pareto = x_pareto_rounded(feasibleMask,:);
f_pareto = f_pareto_raw(feasibleMask,:);
eta_exergy = eta_exergy_raw(feasibleMask);
LCOP_vals  = LCOP_raw(feasibleMask);

fprintf('\nNSGA-II finished (elapsed %.2f min). Exitflag = %d\n', elapsed/60, exitflag);

results = struct('x_pareto_raw',x_pareto_rounded,'f_pareto_raw',f_pareto_raw,'x_pareto',x_pareto,'f_pareto',f_pareto, ...
    'eta_exergy_raw',eta_exergy_raw,'LCOP_raw',LCOP_raw,'eta_exergy',eta_exergy,'LCOP_vals',LCOP_vals,'paretoFeasibleMask',feasibleMask, ...
    'evalLog',evalLog,'evalTable',struct2table(evalLog),'genLog',genLog,'output',output,'elapsed',elapsed,'exitflag',exitflag);
assignin('base','NSGA_results',results);
save(fullfile(saveDir, 'Optimization_results.mat'), 'results', '-v7.3');

    function f = upper_fitness(x)
        x = round(x(:).'); key = sprintf('%d_%d_%d', x(1), x(2), x(3));
        if isKey(cacheMap, key)
            cached = cacheMap(key); f = cached.f; detail = cached.detail; cacheHit = true;
        else
            cacheHit = false;
            try
                [f, detail] = optimize_midlayer_ploygeneration(x(1), x(2), x(3)); f = f(:).';
            catch
                f = [1e6, 1e9];
                detail = struct('feasible',false,'h2_violation',1e5,'bestX',[],'bestProduct',NaN,'mass_Product_annual',NaN,'mass_MeOH_annual',NaN,'mass_NH3_annual',NaN,'H2_spill_annual',NaN);
            end
            cacheMap(key) = struct('f', f, 'detail', detail);
        end
        evalCounter = evalCounter + 1;
        evalLog(evalCounter).evalID = evalCounter;
        evalLog(evalCounter).C_EL = x(1); evalLog(evalCounter).C_BT = x(2); evalLog(evalCounter).C_H2 = x(3);
        evalLog(evalCounter).cacheKey = key; evalLog(evalCounter).cacheHit = cacheHit;
        evalLog(evalCounter).feasible = isfield(detail,'feasible') && detail.feasible;
        evalLog(evalCounter).f1 = f(1); evalLog(evalCounter).f2 = f(2);
        evalLog(evalCounter).eta_exergy = -f(1); evalLog(evalCounter).LCOP = f(2);
        evalLog(evalCounter).h2_violation = get_h2_violation(detail);
    end

    function [c, ceq] = upper_nonlcon(x)
        x = round(x(:).'); key = sprintf('%d_%d_%d', x(1), x(2), x(3));
        if ~isKey(cacheMap, key)
            [f, detail] = optimize_midlayer_ploygeneration(x(1), x(2), x(3)); %#ok<ASGLU>
            cacheMap(key) = struct('f', f(:).', 'detail', detail);
        end
        res = cacheMap(key);
        if isfield(res,'detail') && isfield(res.detail,'feasible') && res.detail.feasible
            c = -1;
        else
            c = max(get_h2_violation(res.detail), 1e-6);
        end
        ceq = [];
    end

    function v = get_h2_violation(detail)
        if isfield(detail,'h2_violation') && isfinite(detail.h2_violation)
            v = max(detail.h2_violation,0);
        else
            v = 1;
        end
    end

    function [state, options, optchanged] = save_checkpoint_outputfcn(options, state, flag)
        optchanged = false;
        if strcmp(flag, 'iter')
            gen = state.Generation;
            genLog(end+1).gen = gen; genLog(end).population = state.Population; genLog(end).scores = state.Score; %#ok<AGROW>
        end
    end
end
