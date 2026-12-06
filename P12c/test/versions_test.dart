import 'package:test/test.dart';
import 'package:hotel_booking/reservations/src/versions.dart';
void main(){
 const current={'A':3,'B':1};
 test('older',()=>expect(compare({'A':2,'B':1},current),Comparison.older));
 test('same',()=>expect(compare(current,current),Comparison.same));
 test('newer',()=>expect(compare({'A':3,'B':2},current),Comparison.newer));
 test('clash',()=>expect(compare({'A':2,'B':2},current),Comparison.clash));
 test('missing counter is zero',()=>expect(compare({}, {'A':1}),Comparison.older));
 test('advance merges and increments A',()=>expect(advance({'A':3,'B':2},current),{'A':4,'B':2}));
 test('offline edit conflicts after online edit',()=>expect(compare({'A':3,'B':2},{'A':4,'B':1}),Comparison.clash));
}
