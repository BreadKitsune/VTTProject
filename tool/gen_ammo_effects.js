// Uso: node tool/gen_ammo_effects.js <raiz do projeto> games/_shared/ammo_effects.json
// Gera games/_shared/ammo_effects.json: efeitos automatizáveis das munições
// mágicas/tecnológicas dos catálogos (texto + regras do Foundry) + ajustes à mão.
const fs=require('fs');const root=require('path').resolve(process.argv[2]);
const conds=['blinded','clumsy','confused','dazzled','doomed','drained','enfeebled','fatigued','frightened','off-guard','prone','sickened','slowed','stunned','stupefied','unconscious','immobilized','petrified'];
const out={};const report=[];
const grab=(t)=>{const arr=[];for(const c of conds){const r=new RegExp('\\b'+c.replace('-','[- ]')+'(?: (\\d))?','i');const mm=(t||'').match(r);if(mm)arr.push({id:c.replace('-','_'),value:mm[1]?+mm[1]:1})}return arr};
const dur=(t)=>{if(!t)return undefined;if(/for 1 round|until the start of your next turn|until the end of (its|your) next turn/.test(t))return 1;const m=t.match(/for (\d+) rounds/);if(m)return +m[1];if(/1 minute/.test(t))return 10;return undefined};
for(const s of ['pf2e','sf2e']){
  const items=require(root+'/games/'+s+'/_items.json').items;const det=require(root+'/games/'+s+'/_items_detail.json').items;
  for(const i of items){
    const isAmmo=/ammun/i.test(i.subcategory||'')||i.tipo=='ammo';
    if(!isAmmo||!(i.level>0))continue;
    if(/battery|chem_tank|magazine|^rounds_|feather_token|projectile_ammo/.test(i.id))continue;
    const d=det[i.uuid]||{};const html=d.descEn||'';
    const txt=html.replace(/@UUID\[[^\]]*\]\{([^}]*)\}/g,'$1').replace(/@Damage\[\(?([0-9d+]+)\)?\[([a-z,]+)\][^\]]*\]/g,'$1[$2]').replace(/@Check\[(\w+)[^\]]*\]/g,'$1-save').replace(/@Template\[[^\]]*\]/g,'AREA').replace(/<[^>]+>/g,' ').replace(/\s+/g,' ').trim();
    const rules=(d.sistemaOriginal&&d.sistemaOriginal.rules)||[];
    const e={};
    const head=(txt.match(/^Ammunition ([a-z ,]+?) (Activate|[A-Z])/i)||[])[1]||'';
    let fam=/arrow|bolt/.test(head)?'arrow':/round/.test(head)&&/sling/.test(head)?'any':/round|projectile/i.test(head)?'gunpowder':/sling/.test(head)?'primitive':/any/i.test(head)?'any':null;
    if(!fam){if(/arrow|bolt/.test(i.id))fam='arrow';else if(/bullet|pellet|chrysalis/.test(i.id))fam=/round/.test(i.id)?'gunpowder':'primitive';else fam=s=='sf2e'?'gunpowder':'any';}
    e.family=fam;
    for(const r of rules){
      if(r.key=='DamageDice'&&r.damageType&&r.diceNumber&&r.dieSize){const p={dice:r.diceNumber+r.dieSize,type:r.damageType};if(r.category=='persistent')(e.persistent=e.persistent||[]).push(p);else(e.extra=e.extra||[]).push(p)}
      if(r.key=='FlatModifier'&&r.damageCategory=='splash'&&typeof r.value=='number')e.splash={dice:String(r.value),type:r.damageType};
    }
    if(!e.persistent){for(const m of txt.matchAll(/(\d+d\d+|\d+)\[persistent,(\w+)\]/g))(e.persistent=e.persistent||[]).push({dice:m[1],type:m[2]});
      const m2=txt.match(/dealing (\d+d\d+|\d+) persistent (\w+) damage/);if(m2&&!e.persistent)e.persistent=[{dice:m2[1],type:m2[2]}];}
    if(!e.splash){const m=txt.match(/(\d+) (\w+) splash damage|(\d+) splash (\w+) damage/);if(m)e.splash={dice:m[1]||m[3],type:m[2]||m[4]};}
    let m=txt.match(/takes (\w+) damage instead of the weapon's normal damage type/);if(m)e.damageType=m[1];
    m=txt.match(/[Ii]nstead of (?:its|the Strike's|the weapon's) normal damage,? (?:the ammunition |it )?deals (\d+d\d+)\[(\w+)\]/)||txt.match(/takes (\d+d\d+)\[(\w+)\] damage on a successful hit/);if(m)e.replace={dice:m[1],type:m[2]};
    if(/deals no damage|doesn't deal the Strike's normal damage|don't make an attack roll or deal damage/.test(txt))e.noDamage=true;
    // Área: "AREA, dealing XdY[type] ... (save)".
    const area=html.match(/@Template\[(?:type:)?(burst|emanation)\|distance:(\d+)\]/);
    const areaDmg=txt.match(/AREA,? dealing (\d+d\d+)\[(\w+)\]/)||txt.match(/deals (\d+d\d+)\[(\w+)\] damage in a AREA/);
    if(area&&areaDmg){e.area={radius:Math.max(1,Math.round(+area[2]/5)),dice:areaDmg[1],type:areaDmg[2],includeTarget:area[1]=='burst'}}
    if(!e.extra&&!e.replace&&!e.area){m=txt.match(/(?:an additional|additional|extra) (\d+d\d+) (\w+) damage/)||txt.match(/(?:deals|takes) (\d+d\d+)\[(\w+)\] damage/);if(m&&!/persistent/.test(m[2]))e.extra=[{dice:m[1],type:m[2]}];}
    // Salvaguarda e graus.
    const ck=html.match(/@Check\[(fortitude|reflex|will)\|dc:(\d+)([^\]]*)\]/);
    if(ck){const sv={type:ck[1],dc:+ck[2]};if(/basic/.test(ck[3])||/half damage/.test(txt))sv.basic=true;
      const after=txt.slice(txt.indexOf(ck[1]+'-save'));
      const seg=(name,next)=>{const k=after.search(new RegExp('(^|[^l] )'+name+' '));if(k<0)return null;const rest=after.slice(k+name.length+2);const n=rest.search(/(Critical Success|Success|Critical Failure|Failure|Craft Requirements) /);return n<0?rest:rest.slice(0,n)};
      const sS=seg('Success'),sF=seg('Failure'),sCF=seg('Critical Failure');
      const simple=(after.match(/save or (?:be|become|be knocked) ([^.;]*)/)||[])[1];
      if(simple){sv.fail=grab(simple);const cm=simple.match(/\(([^)]*?) on a critical failure\)/);if(cm)sv.critFail=grab(cm[1]);sv.rounds=dur(simple);}
      else{ if(sS&&!/unaffected/.test(sS)){const g=grab(sS);if(g.length)sv.success=g;}
        if(sF){const g=grab(sF);if(g.length)sv.fail=g;sv.rounds=dur(sF);}
        if(sCF){const g=grab(/As failure|as failure/.test(sCF)?(sF||'')+' '+sCF:sCF);if(g.length)sv.critFail=g;}
        const cm=after.match(/on a critical failure[^.]*/i);if(!sv.critFail&&cm)sv.critFail=grab(cm[0]);}
      for(const k of ['success','fail','critFail'])if(sv[k]&&!sv[k].length)delete sv[k];
      if(sv.rounds===undefined)delete sv.rounds;
      if(e.area)e.area.save=sv;else e.save=sv;
    }
    out[i.id]={sys:s,...e};
  }
}
// Ajustes à mão: o texto não diz o bastante ou o efeito não é de combate.
const off=['penetrating_ammunition','juxtaposition_ammunition','awakened_silver_shot','awakened_cold_iron_shot','awakened_adamantine_shot','golden_chrysalis','stone_bullet','disintegration_bolt','pacifier_ammunition_commercial','pacifier_ammunition_tactical','painter_ammunition','pow_ammunition','iovan_ammunition','coalescing_ammunition','drift_pulse_ammunition','antler_arrow','viper_arrow','mindlock_shot','transposition_ammunition','transposition_ammunition_greater','fate_shot','harpoon_bolt','depth_charge_i','depth_charge_ii','depth_charge_iii','depth_charge_iv','depth_charge_v','depth_charge_vi','depth_charge_vii'];
for(const id of off)if(out[id])out[id]={sys:out[id].sys,family:out[id].family,manual:true};
const fix={
  freeze_ammunition:{save:undefined},
  rhino_shot:{save:{type:'fortitude',dc:19,fail:[{id:'prone',value:1}]}},
  slumber_arrow:{noDamage:true,save:{type:'will',dc:17,critFail:[{id:'slowed',value:1}],rounds:1}},
  reducer_round:{noDamage:true,save:{type:'fortitude',dc:19,fail:[{id:'enfeebled',value:1}],critFail:[{id:'enfeebled',value:2}],rounds:2}},
  dreaming_round:{save:{type:'fortitude',dc:30,success:[{id:'slowed',value:1}],fail:[{id:'slowed',value:1}],critFail:[{id:'unconscious',value:1}],rounds:1}},
  mercy_ammunition:{nonlethal:true},
  terrifying_ammunition:{save:{type:'will',dc:20,success:[{id:'frightened',value:1}],fail:[{id:'frightened',value:2}],critFail:[{id:'frightened',value:3}]}},
  graviton_ammunition:{persistent:undefined,critPersistent:[{dice:'1d6',type:'bludgeoning'}]},
  flesh_eater_ammunition:{critConditions:[{id:'clumsy',value:1}],conditions:undefined},
  accelerator_ammunition:{distanceBonus:true},
  vine_arrow:{critConditions:[{id:'immobilized',value:1}]},
};
for(const [id,f] of Object.entries(fix)){if(!out[id])continue;for(const [k,v] of Object.entries(f)){if(v===undefined)delete out[id][k];else out[id][k]=v}}
for(const [id,e] of Object.entries(out)){
  const auto=!e.manual&&['extra','persistent','critPersistent','splash','damageType','replace','noDamage','area','nonlethal','distanceBonus','conditions','critConditions'].some(k=>e[k]!==undefined)||(e.save&&(e.save.fail||e.save.critFail||e.save.success||e.save.basic));
  if(auto)e.auto=true;delete e.manual;
  if(e.save&&!(e.save.fail||e.save.critFail||e.save.success)&&!(e.save.basic&&(e.extra||e.replace)))delete e.save;
  report.push(id+' '+JSON.stringify(e));
}
for(const e of Object.values(out)){const a=['extra','persistent','critPersistent','splash','damageType','replace','noDamage','area','nonlethal','distanceBonus','conditions','critConditions','save'].some(k=>e[k]!==undefined);if(a)e.auto=true;else delete e.auto}
fs.writeFileSync(process.argv[3],JSON.stringify(out));

const n=Object.values(out);console.log('total',n.length,'auto',n.filter(x=>x.auto).length);
