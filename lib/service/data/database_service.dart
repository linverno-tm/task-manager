import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import '../../models/task_model.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    String path = join(await getDatabasesPath(), 'todo_app.db');
    return await openDatabase(
      path,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tasks(
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        createdAt TEXT NOT NULL,
        deadline TEXT,
        isCompleted INTEGER NOT NULL,
        category TEXT,
        priority INTEGER,
        userId TEXT NOT NULL,
        isSynced INTEGER NOT NULL
      )
    ''');
    await _createPendingDeletes(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createPendingDeletes(db);
    }
  }

  /// Tasks deleted while offline. The row in `tasks` is gone, so without this
  /// record the next sync would download the task from Firestore again.
  Future<void> _createPendingDeletes(Database db) async {
    await db.execute('''
      CREATE TABLE pending_deletes(
        taskId TEXT PRIMARY KEY,
        userId TEXT NOT NULL
      )
    ''');
  }

  // Task qo'shish
  Future<void> insertTask(Task task) async {
    final db = await database;
    await db.insert(
      'tasks',
      task.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Barcha tasklar
  Future<List<Task>> getAllTasks(String userId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'tasks',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'createdAt DESC',
    );
    return List.generate(maps.length, (i) => Task.fromMap(maps[i]));
  }

  // Bugungi tasklar
  Future<List<Task>> getTodayTasks(String userId) async {
    final db = await database;
    final today = DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);
    final endOfDay = DateTime(today.year, today.month, today.day, 23, 59, 59);

    final List<Map<String, dynamic>> maps = await db.query(
      'tasks',
      where: 'userId = ? AND deadline >= ? AND deadline <= ?',
      whereArgs: [
        userId,
        startOfDay.toIso8601String(),
        endOfDay.toIso8601String(),
      ],
    );
    return List.generate(maps.length, (i) => Task.fromMap(maps[i]));
  }

  // Task yangilash
  Future<void> updateTask(Task task) async {
    final db = await database;
    await db.update(
      'tasks',
      task.toMap(),
      where: 'id = ?',
      whereArgs: [task.id],
    );
  }

  // Task o'chirish
  Future<void> deleteTask(String taskId) async {
    final db = await database;
    await db.delete('tasks', where: 'id = ?', whereArgs: [taskId]);
  }

  /// Deletes a task locally and remembers to delete it from Firestore later.
  Future<void> deleteTaskOffline(String userId, String taskId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('pending_deletes', {
        'taskId': taskId,
        'userId': userId,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.delete('tasks', where: 'id = ?', whereArgs: [taskId]);
    });
  }

  /// Clears a user's tasks locally and remembers to delete each one remotely.
  Future<void> clearAllTasksOffline(String userId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.rawInsert(
        'INSERT OR REPLACE INTO pending_deletes (taskId, userId) '
        'SELECT id, userId FROM tasks WHERE userId = ?',
        [userId],
      );
      await txn.delete('tasks', where: 'userId = ?', whereArgs: [userId]);
    });
  }

  Future<Set<String>> getPendingDeletes(String userId) async {
    final db = await database;
    final rows = await db.query(
      'pending_deletes',
      columns: ['taskId'],
      where: 'userId = ?',
      whereArgs: [userId],
    );
    return rows.map((row) => row['taskId'] as String).toSet();
  }

  Future<void> removePendingDelete(String taskId) async {
    final db = await database;
    await db.delete(
      'pending_deletes',
      where: 'taskId = ?',
      whereArgs: [taskId],
    );
  }

  // Sync bo'lmagan tasklar
  Future<List<Task>> getUnsyncedTasks(String userId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'tasks',
      where: 'userId = ? AND isSynced = ?',
      whereArgs: [userId, 0],
    );
    return List.generate(maps.length, (i) => Task.fromMap(maps[i]));
  }

  // Bajarilgan tasklar soni
  Future<int> getCompletedTasksCount(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM tasks WHERE userId = ? AND isCompleted = 1',
      [userId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // Barcha tasklar soni
  Future<int> getTotalTasksCount(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM tasks WHERE userId = ?',
      [userId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // Barcha ma'lumotlarni o'chirish
  Future<void> clearAllTasks(String userId) async {
    final db = await database;
    await db.delete('tasks', where: 'userId = ?', whereArgs: [userId]);
  }

  // Database'ni butunlay o'chirish
  Future<void> deleteDatabase() async {
    String path = join(await getDatabasesPath(), 'todo_app.db');
    await databaseFactory.deleteDatabase(path);
    _database = null;
  }
}
