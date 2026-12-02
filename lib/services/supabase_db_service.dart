import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';
import '../core/supabase_config.dart';
import '../models/module.dart';
import '../models/student.dart';
import '../utils/grade_calculator.dart';

/// Represents a user profile stored in Supabase `public.profiles`.
class SupabaseAccountRecord {
  final String id;
  final String name;
  final String email;
  final String password;
  final String role; // 'Administrator', 'Lecturer', 'Student'
  final String? linkedStudentId;
  final bool isActive;
  final bool isOnline;
  final DateTime? lastSeen;

  const SupabaseAccountRecord({
    required this.id,
    required this.name,
    required this.email,
    required this.password,
    required this.role,
    this.linkedStudentId,
    required this.isActive,
    this.isOnline = false,
    this.lastSeen,
  });

  static DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toLocal();
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  factory SupabaseAccountRecord.fromMap(Map<String, dynamic> map) {
    final rawLinked = map['linked_student_id']?.toString().trim();
    return SupabaseAccountRecord(
      id: (map['id'] ?? '').toString(),
      name: (map['full_name'] ?? map['name'] ?? '').toString().trim(),
      email: (map['email'] ?? '').toString().trim().toLowerCase(),
      password: (map['password'] ?? '').toString(),
      role: (map['role'] ?? 'Student').toString().trim(),
      linkedStudentId: (rawLinked != null && rawLinked.isNotEmpty)
          ? rawLinked.toUpperCase()
          : null,
      isActive: (map['is_active'] as bool?) ?? true,
      isOnline: (map['is_online'] as bool?) ?? false,
      lastSeen: _parseDateTime(map['last_seen']),
    );
  }
}

class DbSnapshot {
  final List<Module> modules;
  final List<Student> students;
  final List<SupabaseAccountRecord> accounts;

  const DbSnapshot({
    required this.modules,
    required this.students,
    required this.accounts,
  });
}

class DbAuthResult {
  final SupabaseAccountRecord? account;
  final String? error;

  const DbAuthResult({this.account, this.error});
}

/// Direct PostgreSQL data access layer via Supabase client.
class SupabaseDbService {
  SupabaseDbService._();
  static final SupabaseDbService instance = SupabaseDbService._();

  SupabaseClient get _client => SuperBaseConfiguration.client;
  String? lastError;

  static bool isValidInstitutionalEmail(String email) {
    final normalized = email.trim().toLowerCase();
    if (!normalized.contains('@')) return false;
    return AppConstants.allowedDomains
        .any((domain) => normalized.endsWith(domain.toLowerCase()));
  }

  static bool isValidEduSlEmail(String email) => isValidInstitutionalEmail(email);

  Future<DbAuthResult> authenticateAccount({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!isValidInstitutionalEmail(normalizedEmail)) {
      return const DbAuthResult(
        error:
            'Only @limkokwing.admin.sl, @limkokwing.edu.sl, and @limkokwing.stu.sl emails are allowed.',
      );
    }

    try {
      final res = await _client
          .from('profiles')
          .select()
          .ilike('email', normalizedEmail)
          .maybeSingle();

      if (res == null) return const DbAuthResult();

      final row = Map<String, dynamic>.from(res);
      if (!((row['is_active'] as bool?) ?? true)) {
        return const DbAuthResult(
          error: 'This account is disabled. Contact the Administrator.',
        );
      }

      final storedPassword = (row['password'] ?? '').toString();
      if (storedPassword.isNotEmpty && storedPassword != password) {
        return const DbAuthResult(error: 'Invalid email or password.');
      }

      lastError = null;
      return DbAuthResult(account: SupabaseAccountRecord.fromMap(row));
    } catch (e) {
      lastError = e.toString();
      return DbAuthResult(error: 'Database connection error: $e');
    }
  }

  Future<DbSnapshot?> fetchAllData() async {
    try {
      final results = await Future.wait([
        fetchModules(),
        fetchStudentsWithMarks(),
        fetchProfiles(),
      ]);
      lastError = null;
      return DbSnapshot(
        modules: results[0] as List<Module>,
        students: results[1] as List<Student>,
        accounts: results[2] as List<SupabaseAccountRecord>,
      );
    } catch (e) {
      lastError = e.toString();
      return null;
    }
  }

  Future<List<Module>> fetchModules() async {
    final rows = await _client
        .from('modules')
        .select()
        .order('module_code', ascending: true);
    return (rows as List)
        .map((r) => Module.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<bool> upsertModule(Module module) async {
    try {
      await _client
          .from('modules')
          .upsert(module.toMap(), onConflict: 'module_code');
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<List<Student>> fetchStudentsWithMarks() async {
    final results = await Future.wait([
      _client.from('students').select().order('student_id', ascending: true),
      _client.from('marks').select(),
    ]);
    final studentRows = results[0] as List;
    final markRows = results[1] as List;

    final marksByStudent = <String, List<Map<String, dynamic>>>{};
    for (final raw in markRows) {
      final row = Map<String, dynamic>.from(raw as Map);
      final sid = (row['student_id'] ?? '').toString().trim().toUpperCase();
      marksByStudent.putIfAbsent(sid, () => []).add(row);
    }

    return studentRows.map((raw) {
      final sRow = Map<String, dynamic>.from(raw as Map);
      final sid = (sRow['student_id'] ?? '').toString().trim().toUpperCase();
      return Student.fromSupabaseRows(
        studentRow: sRow,
        markRows: marksByStudent[sid] ?? const [],
      );
    }).toList();
  }

  Future<bool> upsertStudent(
    Student student, {
    String? email,
    String? emailOverride,
  }) async {
    try {
      await _client.from('students').upsert(
            student.toSupabaseMap(email: email, emailOverride: emailOverride),
            onConflict: 'student_id',
          );
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> updateStudentClassLevelRpc({
    required String studentId,
    required String classCode,
    required String level,
  }) async {
    try {
      await _client.rpc('update_student_class_level', params: {
        'p_student_id': studentId.trim().toUpperCase(),
        'p_class_code': classCode.trim().toUpperCase(),
        'p_level': level.trim(),
      });
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> deleteStudent(String studentId) async {
    try {
      await _client
          .from('students')
          .delete()
          .eq('student_id', studentId.trim().toUpperCase());
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> upsertMark({
    required String studentId,
    required String moduleCode,
    required double score,
  }) async {
    try {
      final grade = GradeCalculator.calculateGrade(score);
      await _client.from('marks').upsert(
        {
          'student_id': studentId.trim().toUpperCase(),
          'module_code': moduleCode.trim().toUpperCase(),
          'score': score,
          'grade': grade,
        },
        onConflict: 'student_id,module_code',
      );
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<List<SupabaseAccountRecord>> fetchProfiles() async {
    final rows = await _client
        .from('profiles')
        .select()
        .order('full_name', ascending: true);
    return (rows as List)
        .map((r) =>
            SupabaseAccountRecord.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<bool> upsertAccount({
    required String name,
    required String email,
    required String password,
    required String role,
    String? linkedStudentId,
    required bool isActive,
    bool isOnline = false,
  }) async {
    try {
      await _client.from('profiles').upsert(
        {
          'full_name': name.trim(),
          'email': email.trim().toLowerCase(),
          'password': password,
          'role': role,
          'linked_student_id': (role == 'Student' &&
                  linkedStudentId != null &&
                  linkedStudentId.trim().isNotEmpty)
              ? linkedStudentId.trim().toUpperCase()
              : null,
          'is_active': isActive,
          'is_online': isOnline,
        },
        onConflict: 'email',
      );
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> setAccountOnlineStatus({
    required String email,
    required bool isOnline,
    DateTime? lastSeen,
  }) async {
    if (email.trim().isEmpty) return false;
    final normalizedEmail = email.trim().toLowerCase();
    final timestampIso = (lastSeen ?? DateTime.now()).toUtc().toIso8601String();
    try {
      await _client
          .from('profiles')
          .update({
            'is_online': isOnline,
            'last_seen': timestampIso,
          })
          .ilike('email', normalizedEmail);
      lastError = null;
      return true;
    } catch (_) {
      // Fallback if `last_seen` column has not been added to `profiles` yet.
      try {
        await _client
            .from('profiles')
            .update({'is_online': isOnline})
            .ilike('email', normalizedEmail);
        lastError = null;
        return true;
      } catch (e) {
        lastError = e.toString();
        return false;
      }
    }
  }

  Future<bool> setAccountActiveStatus({
    required String email,
    required bool isActive,
  }) async {
    try {
      await _client
          .from('profiles')
          .update({'is_active': isActive})
          .ilike('email', email.trim().toLowerCase());
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> updateAccount({
    required String previousEmail,
    required String name,
    required String email,
    required String password,
    required String role,
    String? linkedStudentId,
    required bool isActive,
  }) async {
    try {
      await _client
          .from('profiles')
          .update({
            'full_name': name.trim(),
            'email': email.trim().toLowerCase(),
            'password': password,
            'role': role,
            'linked_student_id': (role == 'Student' &&
                    linkedStudentId != null &&
                    linkedStudentId.trim().isNotEmpty)
                ? linkedStudentId.trim().toUpperCase()
                : null,
            'is_active': isActive,
          })
          .ilike('email', previousEmail.trim().toLowerCase());
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<bool> deleteAccount(String email) async {
    try {
      await _client
          .from('profiles')
          .delete()
          .ilike('email', email.trim().toLowerCase());
      lastError = null;
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }
}