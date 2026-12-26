import 'package:hive_ce/hive.dart';
import '../../models/board.dart';

class BoardAdapter extends TypeAdapter<Board> {
  @override
  final int typeId = 2;

  final String typeName = 'Board';

  @override
  Board read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Board(
      id: fields[0] as String?,
      boardId: fields[1] as int,
      partId: fields[2] as int,
      title: fields[3] as String,
      startSurah: fields[4] as String,
      startVerse: fields[5] as String,
      endSurah: fields[6] as String,
      endVerse: fields[7] as String,
      pageNumber: fields[8] as int?,
      imageMadina: fields[9] as String,
      imageShamrali: fields[10] as String,
      videoUrl: fields[11] as String,
      audioUrl: fields[12] as String,
      hTop: (fields[13] as num).toDouble(),
      hLeft: (fields[14] as num).toDouble(),
      hWidth: (fields[15] as num).toDouble(),
      hHeight: (fields[16] as num).toDouble(),
      createdAt: fields[17] as DateTime?,
      updatedAt: fields[18] as DateTime?,
      tadabburText: fields[19] as String?,
      tadabburVideoUrl: fields[20] as String? ?? '',
      tadabburTeaser: fields[21] as String? ?? '',
    );
  }

  @override
  void write(BinaryWriter writer, Board obj) {
    writer
      ..writeByte(22)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.boardId)
      ..writeByte(2)
      ..write(obj.partId)
      ..writeByte(3)
      ..write(obj.title)
      ..writeByte(4)
      ..write(obj.startSurah)
      ..writeByte(5)
      ..write(obj.startVerse)
      ..writeByte(6)
      ..write(obj.endSurah)
      ..writeByte(7)
      ..write(obj.endVerse)
      ..writeByte(8)
      ..write(obj.pageNumber)
      ..writeByte(9)
      ..write(obj.imageMadina)
      ..writeByte(10)
      ..write(obj.imageShamrali)
      ..writeByte(11)
      ..write(obj.videoUrl)
      ..writeByte(12)
      ..write(obj.audioUrl)
      ..writeByte(13)
      ..write(obj.hTop)
      ..writeByte(14)
      ..write(obj.hLeft)
      ..writeByte(15)
      ..write(obj.hWidth)
      ..writeByte(16)
      ..write(obj.hHeight)
      ..writeByte(17)
      ..write(obj.createdAt)
      ..writeByte(18)
      ..write(obj.updatedAt)
      ..writeByte(19)
      ..write(obj.tadabburText)
      ..writeByte(20)
      ..write(obj.tadabburVideoUrl)
      ..writeByte(21)
      ..write(obj.tadabburTeaser);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) &&
      other is BoardAdapter &&
      runtimeType == other.runtimeType &&
      typeId == other.typeId;
}
