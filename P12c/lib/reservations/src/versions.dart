import 'dart:math';
enum Comparison { same, older, newer, clash }
Comparison compare(Map<String,int> basedOn,Map<String,int> stored){
 final keys={...basedOn.keys,...stored.keys};
 final le=keys.every((k)=>(basedOn[k]??0)<=(stored[k]??0));
 final ge=keys.every((k)=>(basedOn[k]??0)>=(stored[k]??0));
 return le&&ge?Comparison.same:le?Comparison.older:ge?Comparison.newer:Comparison.clash;
}
Map<String,int> advance(Map<String,int> basedOn,Map<String,int> stored){
 final merged={for(final k in {...basedOn.keys,...stored.keys}) k:max(basedOn[k]??0,stored[k]??0)};
 merged['A']=(merged['A']??0)+1;return merged;
}
