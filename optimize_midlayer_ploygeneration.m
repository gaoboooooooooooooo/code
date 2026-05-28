function [z, detail] = optimize_midlayer_ploygeneration(C_EL, C_BT, C_H2)
fprintf('    [Mid-layer] C_EL=%d MW, C_BT=%d MWh, C_H2=%d Wkg\n', C_EL, C_BT, C_H2);
try
    [bestX, bestProduct, lowerInfo] = optimize_lowlayer_GA_ploygeneration(C_EL, C_BT, C_H2);
catch ME
    warning('Lower-layer GA failed: %s', ME.message);
    z = [1e6; 1e9];
    detail = struct('C_EL',C_EL,'C_BT',C_BT,'C_H2',C_H2,'bestX',[],'bestProduct',NaN,'feasible',false, ...
        'h2_violation',1e5,'eta_exergy_system',NaN,'eta_energy_system',NaN,'LCOP',NaN,'mass_Product_annual',NaN, ...
        'mass_MeOH_annual',NaN,'mass_NH3_annual',NaN,'H2_spill_annual',NaN,'lowerInfo',struct());
    return;
end

sim = simulate_annual_ploygeneration(bestX, C_EL, C_BT, C_H2, true);
if ~isfield(sim,'feasible') || ~sim.feasible || ~isfield(sim,'eta_exergy_system') || ~isfield(sim,'LCOP')
    z = [1e6; 1e9];
    detail = struct('C_EL',C_EL,'C_BT',C_BT,'C_H2',C_H2,'bestX',bestX,'bestProduct',bestProduct,'feasible',false, ...
        'h2_violation',infer_violation(sim),'eta_exergy_system',NaN,'eta_energy_system',NaN,'LCOP',NaN, ...
        'mass_Product_annual',NaN,'mass_MeOH_annual',NaN,'mass_NH3_annual',NaN,'H2_spill_annual',NaN,'lowerInfo',lowerInfo);
    return;
end

z = [-sim.eta_exergy_system; sim.LCOP];
detail = struct('C_EL',C_EL,'C_BT',C_BT,'C_H2',C_H2,'bestX',bestX,'bestProduct',bestProduct,'feasible',sim.feasible, ...
    'h2_violation',infer_violation(sim),'mass_Product_annual',sim.mass_Product_annual,'mass_MeOH_annual',sim.mass_MeOH_annual, ...
    'mass_NH3_annual',sim.mass_NH3_annual,'eta_exergy_system',sim.eta_exergy_system,'eta_energy_system',sim.eta_energy_system, ...
    'LCOP',sim.LCOP,'H2_spill_annual',sim.H2_spill_annual,'lowerInfo',lowerInfo);

    function v = infer_violation(simx)
        if isstruct(simx) && isfield(simx,'h2_violation') && isfinite(simx.h2_violation)
            v = max(simx.h2_violation,0);
        else
            v = 1;
        end
    end
end
