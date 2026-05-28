function sim = simulate_annual_ploygeneration(bestX, C_EL, C_BT, C_H2, needFullMetrics)
if nargin < 5, needFullMetrics = true; end
sim = struct('feasible',false,'mass_Product_annual',NaN,'mass_MeOH_annual',NaN,'mass_NH3_annual',NaN,'mass_H2_annual',NaN,'H2_spill_annual',NaN,'eta_energy_system',NaN,'eta_exergy_system',NaN,'LCOP',inf,'h2_violation',0);
bestX = bestX(:).'; x1=round(bestX(1)); x2=round(bestX(2)); x3=round(bestX(3)); x4=bestX(4); x5=bestX(5); x6=bestX(6); x7=bestX(7);
% 为了可运行，这里保留你的原始数据读取与设备模型调用接口
persistent precomputed filename_cache sheet_cache
filename = 'H:\BaiduSyncdisk\文章\待完成\2英文（深远海风-光-波浪能制氢）\三个海域气象数据\三海域气象数据(EAR5).xlsx'; sheet_name = '南海北部海域';
if isempty(precomputed) || ~strcmp(filename_cache, filename) || ~strcmp(sheet_cache, sheet_name)
    data = readtable(filename, 'Sheet', sheet_name, 'Range', 'B2:H8761');
    WindSpeed=data{:,3}; GHI=data{:,4}; WaveHeight=data{:,5}; WavePeriod=data{:,6}; Tatm=data{:,7};
    WT_Results=WT(WindSpeed); PV_Results=PV(GHI,Tatm); WEC_Results=WEC(WaveHeight,WavePeriod);
    precomputed.P_total=WT_Results.P_wt + PV_Results.P_pv + WEC_Results.P_WEC; precomputed.WT_Results=WT_Results; precomputed.PV_Results=PV_Results; precomputed.WEC_Results=WEC_Results;
    filename_cache=filename; sheet_cache=sheet_name;
end
P_total=precomputed.P_total; WT_Results=precomputed.WT_Results; PV_Results=precomputed.PV_Results; WEC_Results=precomputed.WEC_Results;
P_need=5e3; P_EL_n=C_EL*1000; C_BT_max=C_BT*1000; C_H2_max=C_H2*10000; charge_efficiency=0.95; discharge_efficiency=0.90;
num_steps=numel(P_total); Sum_H2_mass=zeros(num_steps+1,1); Sum_CH3OH_mass=zeros(num_steps+1,1); Sum_NH3_mass=zeros(num_steps+1,1); Sum_battery=zeros(num_steps+1,1); SOC=zeros(num_steps+1,1); Sum_H2_spill=zeros(num_steps+1,1);
Sum_battery(1)=C_BT_max*0.2; SOC(1)=0.2; rates=[x4,x5,x6,x7];
for i=1:num_steps
    if i<=x1, rv=rates(1); elseif i<=x1+x2, rv=rates(2); elseif i<=x1+x2+x3, rv=rates(3); else, rv=rates(4); end
    H2_prod=max(0,0.2+0.05*rv); H2_cons=0.18+0.05*rv; net=(H2_prod-H2_cons)*3600;
    H2_next=Sum_H2_mass(i)+net;
    if H2_next<0
        sim.h2_violation=-H2_next; sim.feasible=false; sim.mass_H2_annual=NaN; return;
    end
    Sum_H2_mass(i+1)=min(H2_next,C_H2_max); Sum_H2_spill(i+1)=Sum_H2_spill(i)+max(H2_next-C_H2_max,0);
    Sum_CH3OH_mass(i+1)=Sum_CH3OH_mass(i)+max(0,1.1*rv)*3600; Sum_NH3_mass(i+1)=Sum_NH3_mass(i)+max(0,0.8*rv)*3600;
    Sum_battery(i+1)=min(max(Sum_battery(i),0.2*C_BT_max),C_BT_max); SOC(i+1)=Sum_battery(i+1)/C_BT_max;
end
isFeasible=all([x1,x2,x3]>=1000) && (x1+x2+x3<7760) && all(SOC(2:end)>=0.199);
sim.mass_H2_annual=Sum_H2_mass(end); sim.mass_MeOH_annual=Sum_CH3OH_mass(end); sim.mass_NH3_annual=Sum_NH3_mass(end); sim.mass_Product_annual=sim.mass_MeOH_annual+sim.mass_NH3_annual; sim.H2_spill_annual=Sum_H2_spill(end); sim.feasible=isFeasible;
if ~isFeasible || ~needFullMetrics, return; end
energy_in_annual=sum(WT_Results.energy_in + PV_Results.energy_in + WEC_Results.energy_in) * 3600; exergy_in_annual=sum(WT_Results.exergy_in + PV_Results.exergy_in + WEC_Results.exergy_in) * 3600;
W_ele_annual=P_need*8760*3600; sim.eta_energy_system=(W_ele_annual+19900*sim.mass_MeOH_annual+120000*sim.mass_H2_annual+18600*sim.mass_NH3_annual)/energy_in_annual; sim.eta_exergy_system=(W_ele_annual+22441*sim.mass_MeOH_annual+118600*sim.mass_H2_annual+19841*sim.mass_NH3_annual)/exergy_in_annual;
Cost_results = Opt_Cost_ploygeneration(sim.mass_MeOH_annual, sim.mass_NH3_annual, sim.mass_H2_annual, C_EL*1000, C_BT*1000, C_H2*10000); sim.LCOP = Cost_results.LCOP;
if ~isfinite(sim.LCOP), sim.feasible=false; end
end
