function notes = two_layer_bugfix_patch()
% Patch notes + ready-to-paste replacements for your two-layer optimizer.
% Use this file as a checklist to edit your original MATLAB project files.

notes = {
'1) In optimize_midlayer_ploygeneration: always return detail.h2_violation in all branches.'
'2) In upper_nonlcon: if infeasible, c must be positive and finite; never rely on missing field.'
'3) In upper_fitness catch branch: include detail.h2_violation=1e5 so cache path remains consistent.'
'4) Optional safety: after NSGA output, re-check Pareto points by re-running simulate_annual_ploygeneration and filter infeasible ones.'
};

% =========================
% Replacement A (mid-layer)
% =========================
% In BOTH infeasible return branches, add:
% detail.h2_violation = infer_violation(sim);
%
% Add helper inside optimize_midlayer_ploygeneration:
% function v = infer_violation(sim)
%     if isfield(sim,'h2_violation') && isfinite(sim.h2_violation)
%         v = max(sim.h2_violation,0);
%     else
%         v = 1;  % fallback positive penalty
%     end
% end

% ============================
% Replacement B (upper layer)
% ============================
% Replace upper_nonlcon with logic:
%
% function [c, ceq] = upper_nonlcon(x)
%     x = round(x(:).');
%     key = sprintf('%d_%d_%d', x(1), x(2), x(3));
%
%     if ~isKey(cacheMap, key)
%         [~, detail] = optimize_midlayer_ploygeneration(x(1), x(2), x(3));
%         cacheMap(key) = struct('f',[1e6,1e9], 'detail', detail);
%     end
%
%     res = cacheMap(key);
%     if isfield(res,'detail') && isfield(res.detail,'feasible') && res.detail.feasible
%         c = -1;
%     else
%         if isfield(res.detail,'h2_violation') && isfinite(res.detail.h2_violation)
%             c = max(res.detail.h2_violation, 1e-6);
%         else
%             c = 1;
%         end
%     end
%     ceq = [];
% end

% ========================================
% Replacement C (upper_fitness catch path)
% ========================================
% In upper_fitness catch block, ensure:
% detail.h2_violation = 1e5;

% ==================================
% Replacement D (post-check feasible)
% ==================================
% After obtaining x_pareto_rounded, add strict recheck:
%
% strictFeasible = false(size(x_pareto_rounded,1),1);
% for i = 1:size(x_pareto_rounded,1)
%     x = x_pareto_rounded(i,:);
%     [~, d] = optimize_midlayer_ploygeneration(x(1),x(2),x(3));
%     strictFeasible(i) = isfield(d,'feasible') && d.feasible && ...
%                         isfield(d,'h2_violation') && d.h2_violation<=0;
% end
% feasibleMask = feasibleMask & strictFeasible;

end
