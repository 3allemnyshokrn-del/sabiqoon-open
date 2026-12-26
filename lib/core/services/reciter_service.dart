import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/reciter.dart';

class ReciterService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Stream<List<Reciter>> get recitersStream {
    return _db.collection('reciters').snapshots().map((snapshot) {
      return snapshot.docs.map((doc) => Reciter.fromMap(doc.data(), doc.id)).toList();
    });
  }

  Future<void> addReciter(Reciter reciter) async {
    await _db.collection('reciters').add(reciter.toMap());
  }

  Future<void> updateReciter(Reciter reciter) async {
    await _db.collection('reciters').doc(reciter.id).update(reciter.toMap());
  }

  Future<void> deleteReciter(String id) async {
    await _db.collection('reciters').doc(id).delete();
  }
}
