import 'package:hive_ce/hive.dart';
import '../../models/mistake.dart';

class MistakeAdapter extends TypeAdapter<Mistake> {
  @override
  final int typeId = 0;

  final String typeName = 'Mistake';

  @override
  Mistake read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Mistake(
      id: fields[0] as String,
      sessionId: fields[1] as String,
      boardDocId: fields[6] as String? ?? '',
      boardNumber: fields[9] as int? ?? 1,
      pageNumber: fields[8] as int? ?? 1,
      severity: fields[2] as int,
      paths: (fields[3] as List).map((path) {
        return (path as List).map((point) {
          return <String, double>{
            'x': (point[0] as num).toDouble(),
            'y': (point[1] as num).toDouble(),
          };
        }).toList();
      }).toList(),
      timestamp: fields[4] as DateTime,
      healedFrom: fields[5] as String?,
      markCount: fields[7] as int? ?? 1,
    );
  }

  @override
  void write(BinaryWriter writer, Mistake obj) {
    writer
      ..writeByte(10)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.sessionId)
      ..writeByte(2)
      ..write(obj.boardDocId)
      ..writeByte(3)
      ..write(obj.severity)
      ..writeByte(4)
      ..write(
        obj.paths.map((path) {
          return path.map((point) => [point['x'], point['y']]).toList();
        }).toList(),
      )
      ..writeByte(5)
      ..write(obj.timestamp)
      ..writeByte(6)
      ..write(obj.healedFrom)
      ..writeByte(7)
      ..write(obj.markCount)
      ..writeByte(8)
      ..write(obj.pageNumber)
      ..writeByte(9)
      ..write(obj.boardNumber);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) &&
      other is MistakeAdapter &&
      runtimeType == other.runtimeType &&
      typeId == other.typeId;
}
