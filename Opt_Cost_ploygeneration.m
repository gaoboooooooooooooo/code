function results = Opt_Cost_ploygeneration(annual_MeOH_mass, annual_NH3_mass, annual_H2_mass, C_ELE, C_BT, C_H2)
results = struct('equipment',[],'total_capex',NaN,'total_cost_invest',NaN,'total_cost_annual',NaN,'LCOA',inf,'LCOM',inf,'LCOP',inf,'NPV',-inf,'PBP',inf);
if ~isfinite(annual_MeOH_mass) || ~isfinite(annual_NH3_mass) || ~isfinite(annual_H2_mass) || annual_MeOH_mass<=0 || annual_NH3_mass<=0, return; end
params = struct('W_WT',300000,'W_PV',140000,'W_WEC',60000,'W_ELE',C_ELE,'W_FC',35000,'C_BT',C_BT,'C_H2',C_H2,'interestRate',0.05,'n',20,'zeta',1.06,'Celec',0.065,'CH2',7.7,'userload',5000);
capex = 1300*params.W_WT + 630*params.W_PV + 6200*params.W_WEC + 1500*params.W_ELE + 1000*params.W_FC + 600*params.C_BT + 330*params.C_H2;
CRF = (params.interestRate*(1+params.interestRate)^params.n)/((1+params.interestRate)^params.n-1);
annualized_cost = capex * CRF * params.zeta;
annual_revenue_elec = params.userload*8760*params.Celec; annual_revenue_H2 = annual_H2_mass*params.CH2;
LCOM = (annualized_cost*0.6 - (annual_revenue_elec+annual_revenue_H2)*0.6)/annual_MeOH_mass;
LCOA = (annualized_cost*0.4 - (annual_revenue_elec+annual_revenue_H2)*0.4)/annual_NH3_mass;
LCOP = (annual_MeOH_mass*22.41e3*LCOM + annual_NH3_mass*19.84e3*LCOA)/(annual_MeOH_mass*22.41e3 + annual_NH3_mass*19.84e3);
results.total_capex=capex; results.total_cost_invest=capex; results.total_cost_annual=annualized_cost; results.LCOA=LCOA; results.LCOM=LCOM; results.LCOP=LCOP; results.NPV=NaN; results.PBP=NaN;
end
