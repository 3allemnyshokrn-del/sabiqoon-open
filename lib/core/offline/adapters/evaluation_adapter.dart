import 'package:hive_ce/hive.dart';
import '../../models/mistake.dart';
import '../../models/evaluation.dart';

class EvaluationAdapter extends TypeAdapter<Evaluation> {
  @override
  final int typeId = 1;

  final String typeName = 'Evaluation';

  @override
  Evaluation read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Evaluation(
      boardDocId: fields[0] as String,
      totalMistakes: fields[1] as int,
      healedMistakes: fields[2] as int,
      masteryPercent: (fields[3] as num).toDouble(),
      lastSessionAt: fields[4] as DateTime?,
      nextReviewAt: fields[5] as DateTime?,
      sessionCount: fields[6] as int,
      mistakes: (fields[7] as List?)?.cast<Mistake>() ?? [],
    );
  }

  @override
  void write(BinaryWriter writer, Evaluation obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.boardDocId)
      ..writeByte(1)
      ..write(obj.totalMistakes)
      ..writeByte(2)
      ..write(obj.healedMistakes)
      ..writeByte(3)
      ..write(obj.masteryPercent)
      ..writeByte(4)
      ..write(obj.lastSessionAt)
      ..writeByte(5)
      ..write(obj.nextReviewAt)
      ..writeByte(6)
      ..write(obj.sessionCount)
      ..writeByte(7)
      ..write(obj.mistakes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) &&
      other is EvaluationAdapter &&
      runtimeType == other.runtimeType &&
      typeId == other.typeId;
}
