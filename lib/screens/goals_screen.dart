import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../logic/goal_planner.dart';

class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});
  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}
class _GoalsScreenState extends State<GoalsScreen> with SingleTickerProviderStateMixin {
  late final TabController tabs;
  final target=TextEditingController(), saved=TextEditingController(text:'0'), months=TextEditingController(text:'12');
  final balance=TextEditingController(text:'0'), contribution=TextEditingController(text:'500'), rate=TextEditingController(text:'6'), years=TextEditingController(text:'20');
  String interval='Monthly';
  double v(TextEditingController c)=>double.tryParse(c.text.trim())??0;
  int cents(double x)=>(x*100).round();
  String cash(double x)=>r'$'+x.toStringAsFixed(2);
  @override void initState(){super.initState();tabs=TabController(length:2,vsync:this);}
  @override void dispose(){tabs.dispose();target.dispose();saved.dispose();months.dispose();balance.dispose();contribution.dispose();rate.dispose();years.dispose();super.dispose();}

  @override Widget build(BuildContext context){
    final t=Theme.of(context);
    final validShort=v(target)>0&&v(saved)>=0&&v(months)>0;
    final short=validShort?GoalPlanner.shortTerm(targetCents:cents(v(target)),currentSavingsCents:cents(v(saved)),months:v(months).round(),interval:interval):null;
    final validLong=v(balance)>=0&&v(contribution)>=0&&v(rate)>=0&&v(years)>0;
    final projection=validLong?GoalPlanner.compoundInvestment(startingBalanceCents:cents(v(balance)),periodicContributionCents:cents(v(contribution)),annualReturnPercent:v(rate),years:v(years).round()):null;
    final maxYears=validLong?v(years).round():0;
    final spots=<FlSpot>[];
    if(validLong){for(var y=0;y<=maxYears;y++){final p=GoalPlanner.compoundInvestment(startingBalanceCents:cents(v(balance)),periodicContributionCents:cents(v(contribution)),annualReturnPercent:v(rate),years:y==0?1:y);final value=y==0?cents(v(balance)):p.futureValueCents;spots.add(FlSpot(y.toDouble(),value/100));}}
    return Scaffold(appBar:AppBar(title:const Text('Financial goals'),bottom:TabBar(controller:tabs,tabs:const [Tab(text:'Short-term savings',icon:Icon(Icons.savings_outlined)),Tab(text:'Long-term investing',icon:Icon(Icons.trending_up))])),
      body:TabBarView(controller:tabs,children:[
        ListView(padding:const EdgeInsets.all(20),children:[
          Text('Plan a savings target',style:t.textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800)),
          const SizedBox(height:6),const Text('Set the amount, current savings, deadline and contribution interval. The required contribution is rounded up so the target is covered.'),
          const SizedBox(height:18),
          _field(target,'Target amount (CAD)'),_field(saved,'Already saved (CAD)'),_field(months,'Time to reach goal (months)',integer:true),
          DropdownButtonFormField<String>(value:interval,decoration:const InputDecoration(labelText:'Contribution interval'),items:const ['Weekly','Bi-weekly','Monthly'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>interval=x??interval)),
          const SizedBox(height:18),
          if(short!=null) _result(t,'Required contribution',cash(short.contributionCents/100)+' / '+interval.toLowerCase(), 'Remaining: '+cash(short.remainingCents/100)+' · '+short.contributionPeriods.toString()+' contributions'),
          if(!validShort)const Text('Enter a positive target and saving period.'),
        ]),
        ListView(padding:const EdgeInsets.all(20),children:[
          Text('Project investment growth',style:t.textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800)),
          const SizedBox(height:6),const Text('A scenario calculator using compound growth and regular end-of-month contributions. Returns are assumptions, not forecasts or guarantees.'),
          const SizedBox(height:18),
          _field(balance,'Current invested balance (CAD)'),_field(contribution,'Monthly contribution (CAD)'),_field(rate,'Assumed annual return (%)'),_field(years,'Investment horizon (years)',integer:true),
          const SizedBox(height:18),
          if(projection!=null)...[
            _result(t,'Projected future value',cash(projection.futureValueCents/100),'Total contributed: '+cash(projection.totalContributionsCents/100)+' · Estimated growth: '+cash(projection.estimatedGrowthCents/100)),
            const SizedBox(height:16),
            Card(elevation:0,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Projected portfolio value',style:t.textTheme.titleMedium),const SizedBox(height:12),
              SizedBox(height:230,child:LineChart(LineChartData(
                gridData:const FlGridData(show:true),borderData:FlBorderData(show:false),
                titlesData:FlTitlesData(topTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),rightTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),
                  bottomTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,interval:(maxYears/5).ceilToDouble().clamp(1,double.infinity),getTitlesWidget:(x,m)=>Padding(padding:const EdgeInsets.only(top:6),child:Text('Yr '+x.toInt().toString(),style:t.textTheme.labelSmall)))),
                  leftTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,reservedSize:48,getTitlesWidget:(x,m)=>Text(x>=1000000?(x/1000000).toStringAsFixed(1)+'M':(x/1000).toStringAsFixed(0)+'k',style:t.textTheme.labelSmall)))),
                lineBarsData:[LineChartBarData(spots:spots,isCurved:true,barWidth:3,dotData:const FlDotData(show:false),belowBarData:BarAreaData(show:true))],
              ))),
            ]))),
          ],
          if(!validLong)const Text('Enter non-negative balances/contributions, a non-negative annual return and a positive time horizon.'),
        ]),
      ]));
  }
  Widget _field(TextEditingController c,String label,{bool integer=false})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(controller:c,keyboardType:TextInputType.numberWithOptions(decimal:!integer),onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:label,prefixText:label.contains('CAD')?r'$ ':null)));
  Widget _result(ThemeData t,String label,String value,String detail)=>Card(color:t.colorScheme.primaryContainer,elevation:0,child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:t.textTheme.labelLarge),Text(value,style:t.textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w900,color:t.colorScheme.onPrimaryContainer)),Text(detail,style:t.textTheme.bodySmall)])));
}
