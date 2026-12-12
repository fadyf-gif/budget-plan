import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../logic/canadian_payroll_calculator.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({this.onManageHousehold,super.key});
  final VoidCallback? onManageHousehold;
  @override
  State<DashboardScreen> createState()=>_DashboardScreenState();
}
class _DashboardScreenState extends State<DashboardScreen>{
  Map<String,dynamic> data={};bool loading=true;
  double n(dynamic x)=>(x as num?)?.toDouble()??0;
  String cash(double x)=>r'$'+x.toStringAsFixed(2);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    final p=await SharedPreferences.getInstance(),raw=p.getString('financial_planner_household_v1');
    if(raw!=null)data=jsonDecode(raw) as Map<String,dynamic>;
    if(mounted)setState(()=>loading=false);
  }
  @override Widget build(BuildContext context){
    final t=Theme.of(context);final members=(data['members'] as List? ?? []).cast<Map>();
    final payments=(data['payments'] as List? ?? []).cast<Map>();
    final earners=members.where((m)=>m['role']=='Income earner').toList();
    final gross=earners.fold<double>(0,(s,m)=>s+n(m['gross']));
    final net=earners.fold<double>(0,(s,m)=>s+CanadianPayrollCalculator.calculate(grossAnnualCents:(n(m['gross'])*100).round(),rrspContributionCents:(n(m['rrsp'])*100).round(),additionalDeductionsCents:(n(m['other'])*100).round()).netMonthlyCents/100);
    double monthly(Map p){final a=n(p['amount']);switch(p['interval']){case 'Weekly':return a*52/12;case 'Bi-weekly':return a*26/12;case 'Quarterly':return a/3;case 'Annually':return a/12;default:return a;}}
    final fixed=payments.where((p)=>p['recurring']==true).fold<double>(0,(s,p)=>s+monthly(p));
    final variable=payments.where((p)=>p['recurring']!=true).fold<double>(0,(s,p)=>s+n(p['amount']));
    final expense=fixed+variable;final remaining=net-expense;
    final cats=<String,double>{};
    for(final p in payments){final key=p['category'] as String? ?? 'Other';cats[key]=(cats[key]??0)+(p['recurring']==true?monthly(p):n(p['amount']));}
    final colors=[t.colorScheme.primary,t.colorScheme.secondary,const Color(0xFF7199A5),const Color(0xFFB98A76),const Color(0xFF8B83A8),const Color(0xFF9DA69A)];
    return Scaffold(appBar:AppBar(title:const Text('Financial overview'),actions:[IconButton(onPressed:widget.onManageHousehold,tooltip:'Manage household',icon:const Icon(Icons.people_alt_outlined))]),
      body:loading?const Center(child:CircularProgressIndicator()):Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1200),child:ListView(padding:const EdgeInsets.all(20),children:[
        Text('Your household at a glance',style:t.textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800)),
        const SizedBox(height:6),const Text('Figures are calculated from the household information and spending plan you enter.'),
        const SizedBox(height:16),
        if(members.isEmpty)Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Start by adding your household members and income.'),const SizedBox(height:10),FilledButton.icon(onPressed:widget.onManageHousehold,icon:const Icon(Icons.person_add_alt_1),label:const Text('Add household members'))]))),
        Wrap(spacing:12,runSpacing:12,children:[
          _metric('Gross annual income',cash(gross),t),_metric('Estimated net monthly income',cash(net),t),_metric('Planned monthly expenses',cash(expense),t),_metric('Monthly surplus / shortfall',cash(remaining),t),
        ]),
        const SizedBox(height:20),
        Card(elevation:0,child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Monthly income vs. planned expenses',style:t.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
          const SizedBox(height:6),const Text('Based on entered income, recurring payments and monthly variable-expense estimates.'),
          const SizedBox(height:12),
          SizedBox(height:230,child:BarChart(BarChartData(maxY:[net,expense,1].reduce((a,b)=>a>b?a:b)*1.2,barGroups:[
            BarChartGroupData(x:0,barRods:[BarChartRodData(toY:net,color:t.colorScheme.primary,width:30,borderRadius:BorderRadius.circular(5))]),
            BarChartGroupData(x:1,barRods:[BarChartRodData(toY:fixed,color:t.colorScheme.secondary,width:30,borderRadius:BorderRadius.circular(5))]),
            BarChartGroupData(x:2,barRods:[BarChartRodData(toY:variable,color:colors[2],width:30,borderRadius:BorderRadius.circular(5))]),
          ],gridData:const FlGridData(show:true),borderData:FlBorderData(show:false),titlesData:FlTitlesData(topTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),rightTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),leftTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,reservedSize:48,getTitlesWidget:(v,m)=>Text(v.toInt().toString(),style:t.textTheme.labelSmall))),bottomTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,getTitlesWidget:(v,m){const labels=['Net income','Recurring','Variable'];final i=v.toInt();return i>=0&&i<labels.length?Padding(padding:const EdgeInsets.only(top:8),child:Text(labels[i],style:t.textTheme.labelSmall)):const SizedBox.shrink();})))))),
        ]))),
        const SizedBox(height:14),
        Card(elevation:0,child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Expense allocation',style:t.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
          const SizedBox(height:12),
          if(cats.isEmpty)const Text('Add recurring payments and variable expenses to see category allocation.')
          else Row(children:[
            Expanded(child:SizedBox(height:210,child:PieChart(PieChartData(centerSpaceRadius:42,sectionsSpace:3,sections:cats.entries.toList().asMap().entries.map((e)=>PieChartSectionData(value:e.value.value,color:colors[e.key%colors.length],showTitle:false,radius:26)).toList())))),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:cats.entries.toList().asMap().entries.map((e)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[Container(width:9,height:9,decoration:BoxDecoration(color:colors[e.key%colors.length],shape:BoxShape.circle)),const SizedBox(width:7),Expanded(child:Text(e.value.key,style:t.textTheme.bodySmall)),Text(cash(e.value.value),style:t.textTheme.labelSmall)]))).toList())),
          ]),
        ]))),
        const SizedBox(height:16),
        Card(color:t.colorScheme.surfaceContainerHighest,child:const Padding(padding:EdgeInsets.all(14),child:Text('These are planning estimates, not bank-synchronized actuals. Net income uses the app’s 2026 Ontario payroll estimate. Entered variable expenses are treated as typical monthly amounts.'))),
      ]))));
  }
  Widget _metric(String title,String value,ThemeData t)=>SizedBox(width:250,child:Card(elevation:0,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:t.textTheme.bodySmall),const SizedBox(height:7),Text(value,style:t.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))]))));
}
