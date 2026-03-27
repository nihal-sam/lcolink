import 'package:isar/isar.dart';

part 'customer_log_model.g.dart';

@collection
class CustomerLogModel {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  int? logId; // The actual ID from the API

  @Index()
  int? userId; // The customer ID to filter by

  String? type;
  String? action;

  // We store the full JSON string to easily parse nested objects like 'detail'
  String? rawJson;

  DateTime? createdAt;
}