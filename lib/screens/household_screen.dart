import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../logic/canadian_payroll_calculator.dart';

class HouseholdScreen extends StatefulWidget {
  const HouseholdScreen({super.key});
  @override
  State<HouseholdScreen> createState() => _HouseholdScreenState();
}
class _HouseholdScreenState extends State<HouseholdScreen> {
  static const _key = 'financial_planner_household_v1';
  List<Map<String,dynamic>> members = [], payments = [];
  bool loading = true;
  double n(dynamic v) => (v as num?)?.toDouble() ?? 0;
  int c(double v) => (v * 100).round();
  String money(double v) => r'$' + v.toStringAsFixed(2);
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final p = await SharedPreferences.getInstance(), raw = p.getString(_key);
    if (raw != null) { final d = jsonDecode(raw) as Map<String,dynamic>;
      members = (d['members'] as List? ?? []).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
      payments = (d['payments'] as List? ?? []).map((e)=>Map<String,dynamic>.from(e as Map)).toList(); }
    if (mounted) setState(()=>loading=false);
  }
  Future<void> save() async { final p=await SharedPreferences.getInstance(); await p.setString(_key,jsonEncode({'members':members,'payments':payments})); }

  Future<void> addMember() async {
    final name=TextEditingController(), gross=TextEditingController(), rrsp=TextEditingController(text:'0'), tfsa=TextEditingController(text:'0'), resp=TextEditingController(text:'0'), other=TextEditingController(text:'0'), rrspBalance=TextEditingController(text:'0'), tfsaBalance=TextEditingController(text:'0'), respBalance=TextEditingController(text:'0');
    var role='Income earner';
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(context)=>StatefulBuilder(builder:(context,refresh)=>AlertDialog(
      title:const Text('Add household member'), content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),
        DropdownButtonFormField<String>(value:role,decoration:const InputDecoration(labelText:'Financial role'),items:const [DropdownMenuItem(value:'Income earner',child:Text('Income earner')),DropdownMenuItem(value:'Financial dependant',child:Text('Financial dependant'))],onChanged:(v)=>refresh(()=>role=v??role)),
        if(role=='Income earner') ...[
          for(final item in <(TextEditingController,String)>[(gross,'Annual gross employment income'),(rrspBalance,'Current RRSP balance'),(rrsp,'Annual RRSP contribution'),(tfsaBalance,'Current TFSA balance'),(tfsa,'Annual TFSA contribution'),(other,'Other annual payroll deductions')])
            TextField(controller:item.$1,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:item.$2,prefixText:r'$ ')),
        ],
        if(role=='Financial dependant') ...[
          TextField(controller:respBalance,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Current RESP beneficiary balance',prefixText:r'$ ')),
          TextField(controller:resp,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Annual RESP contribution for this beneficiary',prefixText:r'$ ')),
        ],
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:(){
        double val(TextEditingController x)=>double.tryParse(x.text.trim())??0;
        if(name.text.trim().isEmpty || [gross,rrsp,tfsa,resp,other,rrspBalance,tfsaBalance,respBalance].any((x)=>val(x)<0))return;
        Navigator.pop(context,{'name':name.text.trim(),'role':role,'gross':val(gross),'rrsp':val(rrsp),'tfsa':val(tfsa),'resp':val(resp),'other':val(other),'rrspBalance':val(rrspBalance),'tfsaBalance':val(tfsaBalance),'respBalance':val(respBalance)});
      },child:const Text('Save member'))],
    )));
    if(result!=null){setState(()=>members.add(result));await save();}
  }

  Future<void> addPayment(bool recurring) async {
    final title=TextEditingController(), amount=TextEditingController();
    var interval='Monthly', category=recurring?'Housing':'Groceries';
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(context)=>StatefulBuilder(builder:(context,refresh)=>AlertDialog(
      title:Text(recurring?'Add recurring payment':'Add variable expense'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'Description')),
        TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Amount',prefixText:r'$ ')),
        DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'Category'),items:(recurring?['Housing','Utilities','Insurance','Debt payment','Subscriptions','Childcare','Other']:['Groceries','Dining and outings','Gifts','Shopping','Transport','Other']).map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>category=v??category)),
        if(recurring) DropdownButtonFormField<String>(value:interval,decoration:const InputDecoration(labelText:'Payment interval'),items:['Weekly','Bi-weekly','Monthly','Quarterly','Annually'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>interval=v??interval)),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:(){
        final v=double.tryParse(amount.text.trim());if(title.text.trim().isEmpty||v==null||v<=0)return;
        Navigator.pop(context,{'title':title.text.trim(),'amount':v,'category':category,'interval':interval,'recurring':recurring});
      },child:const Text('Save'))],
    )));
    if(result!=null){setState(()=>payments.add(result));await save();}
  }
  double monthly(Map<String,dynamic> p){final v=n(p['amount']);switch(p['interval']){case 'Weekly':return v*52/12;case 'Bi-weekly':return v*26/12;case 'Quarterly':return v/3;case 'Annually':return v/12;default:return v;}}

  @override
  Widget build(BuildContext context){
    final t=Theme.of(context);if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final earners=members.where((m)=>m['role']=='Income earner').toList();
    final gross=earners.fold<double>(0,(s,m)=>s+n(m['gross']));
    final net=earners.fold<double>(0,(s,m)=>s+CanadianPayrollCalculator.calculate(grossAnnualCents:c(n(m['gross'])),rrspContributionCents:c(n(m['rrsp'])),additionalDeductionsCents:c(n(m['other']))).netAnnualCents/100);
    final fixed=payments.where((p)=>p['recurring']==true).fold<double>(0,(s,p)=>s+monthly(p));
    final variable=payments.where((p)=>p['recurring']!=true).fold<double>(0,(s,p)=>s+n(p['amount']));
    return Scaffold(appBar:AppBar(title:const Text('Household finances')),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1050),child:ListView(padding:const EdgeInsets.all(20),children:[
      Text('Household overview',style:t.textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800)),
      const Text('Track income earners, financial dependants and household commitments. Estimates use 2026 Ontario assumptions.'),
      const SizedBox(height:16),
      Wrap(spacing:10,runSpacing:10,children:[metric('Annual gross income',money(gross),t),metric('Estimated annual net',money(net),t),metric('Monthly commitments',money(fixed+variable),t)]),
      const SizedBox(height:24),
      Row(children:[Expanded(child:Text('Household members',style:t.textTheme.titleLarge)),FilledButton.icon(onPressed:addMember,icon:const Icon(Icons.person_add_alt_1),label:const Text('Add member'))]),
      if(members.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('No household members added.'))),
      ...members.asMap().entries.map((entry){
        final i=entry.key,m=entry.value,earner=m['role']=='Income earner';
        final estimate=earner?CanadianPayrollCalculator.calculate(grossAnnualCents:c(n(m['gross'])),rrspContributionCents:c(n(m['rrsp'])),additionalDeductionsCents:c(n(m['other']))):null;
        final refund=earner?CanadianPayrollCalculator.estimatedRrspTaxSavingsCents(grossAnnualCents:c(n(m['gross'])),contributionCents:c(n(m['rrsp'])))/100:0.0;
        final grant=!earner?CanadianPayrollCalculator.estimatedBasicCesgCents(c(n(m['resp'])))/100:0.0;
        return Card(elevation:0,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[CircleAvatar(child:Icon(earner?Icons.work_outline:Icons.family_restroom)),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m['name'],style:t.textTheme.titleMedium),Text(m['role'],style:t.textTheme.bodySmall)])),IconButton(onPressed:()async{setState(()=>members.removeAt(i));await save();},icon:const Icon(Icons.delete_outline))]),
          if(estimate!=null)...[
            const Divider(),Text('Estimated net: '+money(estimate.netAnnualCents/100)+' annually · '+money(estimate.netMonthlyCents/100)+' monthly'),
            Text('Income tax: '+money(estimate.totalTaxCents/100)+' · CPP/CPP2: '+money((estimate.cppCents+estimate.cpp2Cents)/100)+' · EI: '+money(estimate.eiCents/100)),
            Text('Registered account balances — RRSP: '+money(n(m['rrspBalance']))+' · TFSA: '+money(n(m['tfsaBalance']))),
            Text('RRSP estimated tax reduction: '+money(refund)+' · TFSA tax deduction: \\$0'),
          ],
          if(!earner)...[
            const Divider(),
            Text('RESP beneficiary balance: '+money(n(m['respBalance']))),
            Text('Annual RESP contribution: '+money(n(m['resp']))+' · Estimated basic CESG: '+money(grant)),
            Text('CESG is a government grant, not a tax refund. This estimate excludes catch-up room and income-tested additional grants.',style:t.textTheme.bodySmall),
          ],
        ])));
      }),
      const SizedBox(height:20),
      Row(children:[Expanded(child:Text('Recurring payments',style:t.textTheme.titleLarge)),IconButton(onPressed:()=>addPayment(true),icon:const Icon(Icons.add_circle_outline))]),
      const Text('Annualized to monthly equivalents.'),
      ...payments.where((p)=>p['recurring']==true).map((p)=>paymentTile(p,monthly(p),t)),
      const SizedBox(height:18),
      Row(children:[Expanded(child:Text('Variable expenses',style:t.textTheme.titleLarge)),IconButton(onPressed:()=>addPayment(false),icon:const Icon(Icons.add_circle_outline))]),
      const Text('Enter typical monthly spending for groceries, outings, gifts and flexible expenses.'),
      ...payments.where((p)=>p['recurring']!=true).map((p)=>paymentTile(p,n(p['amount']),t)),
      const SizedBox(height:16),
      Card(color:t.colorScheme.surfaceContainerHighest,child:const Padding(padding:EdgeInsets.all(14),child:Text('Tax model: 2026 Ontario federal/provincial brackets, basic personal credits, Ontario health premium, CPP/CPP2 and EI caps. This is a planning estimate, not a pay-stub or CRA PDOC replacement. RRSP savings are estimated from tax difference; TFSA contributions are not deductible; RESP contributions are not deductible and may qualify for CESG.'))),
    ]))));
  }
  Widget metric(String label,String value,ThemeData t)=>SizedBox(width:250,child:Card(elevation:0,child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:t.textTheme.bodySmall),Text(value,style:t.textTheme.titleLarge)]))));
  Widget paymentTile(Map<String,dynamic> p,double v,ThemeData t)=>Card(elevation:0,child:ListTile(title:Text(p['title']),subtitle:Text(p['category']+' · '+(p['recurring']==true?p['interval']:'Variable / month')),trailing:Text(money(v)+'/mo'),onLongPress:()async{setState(()=>payments.remove(p));await save();}));
}
