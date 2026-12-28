import 'package:flutter_test/flutter_test.dart';
import 'package:my_tp_2/models/task_model.dart';
import 'package:my_tp_2/service/data/database_service.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Task _task(String id, {String userId = 'user-1'}) => Task(
  id: id,
  title: 'Task $id',
  description: '',
  createdAt: DateTime(2026, 1, 15),
  userId: userId,
  isSynced: true,
);

void main() {
  final service = DatabaseService();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async => service.deleteDatabase());
  tearDownAll(() async => service.deleteDatabase());

  test('an offline delete removes the task and queues the remote delete', () async {
    await service.insertTask(_task('a'));
    await service.insertTask(_task('b'));

    await service.deleteTaskOffline('user-1', 'a');

    final left = await service.getAllTasks('user-1');
    expect(left.map((t) => t.id), ['b']);
    expect(await service.getPendingDeletes('user-1'), {'a'});
  });

  test('a finished remote delete leaves the queue', () async {
    await service.insertTask(_task('a'));
    await service.deleteTaskOffline('user-1', 'a');

    await service.removePendingDelete('a');

    expect(await service.getPendingDeletes('user-1'), isEmpty);
  });

  test('clearing offline queues only that user\'s tasks', () async {
    await service.insertTask(_task('a'));
    await service.insertTask(_task('b'));
    await service.insertTask(_task('c', userId: 'user-2'));

    await service.clearAllTasksOffline('user-1');

    expect(await service.getAllTasks('user-1'), isEmpty);
    expect(await service.getPendingDeletes('user-1'), {'a', 'b'});
    expect(await service.getPendingDeletes('user-2'), isEmpty);
    expect((await service.getAllTasks('user-2')).map((t) => t.id), ['c']);
  });

  test('a version 1 database keeps its tasks after the upgrade', () async {
    final path = join(await getDatabasesPath(), 'todo_app.db');
    final old = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(
          'CREATE TABLE tasks(id TEXT PRIMARY KEY, title TEXT NOT NULL, '
          'description TEXT, createdAt TEXT NOT NULL, deadline TEXT, '
          'isCompleted INTEGER NOT NULL, category TEXT, priority INTEGER, '
          'userId TEXT NOT NULL, isSynced INTEGER NOT NULL)',
        ),
      ),
    );
    await old.insert('tasks', _task('old').toMap());
    await old.close();

    expect((await service.getAllTasks('user-1')).map((t) => t.id), ['old']);
    await service.deleteTaskOffline('user-1', 'old');
    expect(await service.getPendingDeletes('user-1'), {'old'});
  });
}
