import 'package:equatable/equatable.dart';

class InboxAttachment extends Equatable {
  const InboxAttachment({
    required this.id,
    required this.name,
    required this.size,
    required this.type,
    required this.dataUrl,
  });
  static const maxBytes = 10 * 1024 * 1024;
  final String id, name, type, dataUrl;
  final int size;
  factory InboxAttachment.fromJson(Map<String, dynamic> json) =>
      InboxAttachment(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        size: json['size'] is num
            ? (json['size'] as num).toInt()
            : int.tryParse(json['size']?.toString() ?? '') ?? 0,
        type: json['type']?.toString() ?? 'application/octet-stream',
        dataUrl: json['dataUrl']?.toString() ?? '',
      );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'type': type,
    'dataUrl': dataUrl,
  };
  InboxAttachment copyWith({
    String? id,
    String? name,
    int? size,
    String? type,
    String? dataUrl,
  }) => InboxAttachment(
    id: id ?? this.id,
    name: name ?? this.name,
    size: size ?? this.size,
    type: type ?? this.type,
    dataUrl: dataUrl ?? this.dataUrl,
  );
  @override
  List<Object?> get props => [id, name, size, type, dataUrl];
}
