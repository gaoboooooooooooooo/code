function [bestX, bestProduct, lowerInfo] = optimize_lowlayer_GA_ploygeneration(C_EL, C_BT, C_H2)
nVar = 7; lb = [1000 1000 1000 1 1 1 1]; ub = [3000 3000 3000 4 4 4 4]; IntCon = 1:7;
opts = optimoptions('ga','PopulationSize',35,'MaxGenerations',18,'Display','off','UseParallel',false);
cacheMap = containers.Map('KeyType','char','ValueType','any'); cacheHitCount = 0; cacheMissCount = 0;
[xbest, fbest, exitflag, output, population, scores] = ga(@(x)fitness_lowlayer(x),nVar,[],[],[],[],lb,ub,@(x)nonlcon_lowlayer(x),IntCon,opts);
xbest = round(xbest(:).'); rates_map = [0.4 0.5 0.6 0.7]; bestX = xbest; bestX(4:7) = rates_map(xbest(4:7)); bestProduct = -fbest;
lowerInfo = struct('xbest_raw',xbest,'xDecoded',bestX,'fbest',fbest,'bestProduct',bestProduct,'exitflag',exitflag,'output',output,'population',population,'scores',scores,'cacheHitCount',cacheHitCount,'cacheMissCount',cacheMissCount);
    function z = fitness_lowlayer(x)
        [xUse, sim, isFeasible] = evaluate_candidate(x);
        if any(xUse(1:3) < 1000) || (xUse(1)+xUse(2)+xUse(3) > 7760), z = Inf; return; end
        if ~isFeasible || ~isfield(sim,'mass_Product_annual') || ~isfinite(sim.mass_Product_annual), z = Inf; else, z = -sim.mass_Product_annual; end
    end
    function [c, ceq] = nonlcon_lowlayer(x)
        [xUse, ~, isFeasible] = evaluate_candidate(x);
        if any(xUse(1:3) < 1000) || (xUse(1)+xUse(2)+xUse(3) > 7760) || ~isFeasible, c = 1; else, c = -1; end
        ceq = [];
    end
    function [xUse, sim, isFeasible] = evaluate_candidate(x)
        xUse = round(x(:).'); xUse(4:7) = min(max(round(xUse(4:7)),1),4);
        key = sprintf('%d_%d_%d_%d_%d_%d_%d',xUse);
        if isKey(cacheMap,key), cc = cacheMap(key); sim = cc.sim; isFeasible = cc.isFeasible; cacheHitCount = cacheHitCount + 1; return; end
        rates_map_local = [0.4 0.5 0.6 0.7]; xDecoded = [xUse(1:3), rates_map_local(xUse(4:7))];
        sim = simulate_annual_ploygeneration(xDecoded, C_EL, C_BT, C_H2, false);
        isFeasible = isfield(sim,'feasible') && sim.feasible;
        cacheMap(key) = struct('sim',sim,'isFeasible',isFeasible,'xUse',xUse,'xDecoded',xDecoded); cacheMissCount = cacheMissCount + 1;
    end
end
