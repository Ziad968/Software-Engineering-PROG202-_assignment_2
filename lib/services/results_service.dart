import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';
import '../core/supabase_config.dart';
import '../models/module.dart';
import '../models/student.dart';
import '../utils/grade_calculator.dart';
import 'supabase_db_service.dart';

/// Represents a user account in LSRMS.
class UserAccount {
  final String name;
  String email;
  String password;
  String role; // 'Administrator', 'Lecturer', 'Student'
  final String? linkedStudentId;
  bool isActive;
  bool isOnline;
  DateTime? lastSeen;

  UserAccount({
    required this.name,
    required this.email,
    required this.password,
    required this.role,
    this.linkedStudentId,
    this.isActive = true,
    this.isOnline = false,
    this.lastSeen,
  });
}

/// Result of an authentication attempt.
class AuthResult {
  final UserAccount? account;
  final String? error;

  const AuthResult({this.account, this.error});
}

/// Singleton state & business logic layer holding students, modules, marks,
/// user accounts, role-based permissions, Realtime listener, and Supabase persistence.
class ResultsService extends ChangeNotifier {
  static const Duration onlinePresenceTimeout = Duration(minutes: 3);
  static const Duration _presenceTickInterval = Duration(seconds: 30);

  ResultsService._internal() {
    _seedInitialData();
  }

  static final ResultsService instance = ResultsService._internal();

  final SupabaseDbService _db = SupabaseDbService.instance;

  final List<Student> _students = [];
  final List<Module> _modules = [];
  final List<UserAccount> _accounts = [];

  String _currentUserEmail = '';
  String _currentUserRole = AppConstants.roleAdministrator;
  String _currentUserNameOverride = '';
  bool _isSyncing = false;

  RealtimeChannel? _realtimeChannel;
  Timer? _realtimeDebounce;
  Timer? _presenceTimer;

  List<Student> get students => List.unmodifiable(_students);
  List<Module> get modules => List.unmodifiable(_modules);
  List<UserAccount> get accounts => List.unmodifiable(_accounts);
  String get currentUserEmail => _currentUserEmail;
  String get currentUserRole => _currentUserRole;
  bool get isSyncing => _isSyncing;

  /// Resolves the display name for personalized greetings.
  String get currentUserName {
    final acc = currentAccount;
    if (acc != null && acc.name.trim().isNotEmpty) {
      return _extractFirstName(acc.name.trim());
    }
    final stu = currentStudentRecord;
    if (stu != null && stu.firstName.trim().isNotEmpty) {
      return stu.firstName.trim();
    }
    if (_currentUserNameOverride.trim().isNotEmpty) {
      return _extractFirstName(_currentUserNameOverride.trim());
    }
    if (_currentUserEmail.contains('@')) {
      final localPart = _currentUserEmail.split('@').first.trim();
      final token = localPart.split(RegExp(r'[._-]')).first;
      if (token.isNotEmpty) {
        return token[0].toUpperCase() + token.substring(1);
      }
    }
    return _currentUserRole;
  }

  String _extractFirstName(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    return parts.isNotEmpty && parts.first.isNotEmpty ? parts.first : fullName;
  }

  bool get isAdmin => _currentUserRole == AppConstants.roleAdministrator;
  bool get isLecturer => _currentUserRole == AppConstants.roleLecturer;
  bool get isStudent => _currentUserRole == AppConstants.roleStudent;

  bool get canManageAccounts => isAdmin;
  bool get canManageStudentsAndModules => isAdmin;
  bool get canRecordMarks => isAdmin || isLecturer;
  bool get canViewAllStudents => isAdmin || isLecturer;

  int get activeAccountsCount => _accounts.where((a) => a.isActive).length;
  int get inactiveAccountsCount => _accounts.where((a) => !a.isActive).length;

  /// Determines whether an account should be treated as actively online.
  /// Stale sessions whose lastSeen exceeds [onlinePresenceTimeout] become offline automatically.
  bool isAccountEffectivelyOnline(UserAccount account) {
    final isSelf = _currentUserEmail.isNotEmpty &&
        account.email.trim().toLowerCase() ==
            _currentUserEmail.trim().toLowerCase();
    if (isSelf) {
      return account.isOnline;
    }

    if (!account.isOnline || account.lastSeen == null) {
      return false;
    }

    final elapsed = DateTime.now().difference(account.lastSeen!);
    return elapsed <= onlinePresenceTimeout;
  }

  int get onlineAccountsCount =>
      _accounts.where(isAccountEffectivelyOnline).length;

  int get offlineAccountsCount =>
      _accounts.where((a) => !isAccountEffectivelyOnline(a)).length;

  UserAccount? get currentAccount {
    if (_currentUserEmail.isEmpty) return null;
    final normalized = _currentUserEmail.trim().toLowerCase();
    for (final acc in _accounts) {
      if (acc.email.toLowerCase() == normalized) {
        return acc;
      }
    }
    return null;
  }

  Student? get currentStudentRecord {
    if (!isStudent) return null;

    final acc = currentAccount;
    if (acc?.linkedStudentId != null &&
        acc!.linkedStudentId!.trim().isNotEmpty) {
      final linked = findStudent(acc.linkedStudentId!);
      if (linked != null) return linked;
    }

    if (_currentUserEmail.isNotEmpty) {
      final prefix = _currentUserEmail.split('@').first.trim().toUpperCase();
      final byId = findStudent(prefix);
      if (byId != null) return byId;

      for (final s in _students) {
        final fullNameSlug =
            '${s.firstName}.${s.lastName}'.toLowerCase().replaceAll(' ', '');
        if (_currentUserEmail.toLowerCase().startsWith(fullNameSlug)) {
          return s;
        }
      }
    }

    return _students.isNotEmpty ? _students.first : null;
  }

  List<Student> get visibleStudents {
    if (canViewAllStudents) return students;
    final self = currentStudentRecord;
    return self != null ? [self] : const [];
  }

  void _startPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(_presenceTickInterval, (_) {
      if (_currentUserEmail.isEmpty) {
        _presenceTimer?.cancel();
        return;
      }
      final now = DateTime.now();
      final normalized = _currentUserEmail.trim().toLowerCase();
      for (final acc in _accounts) {
        if (acc.email.toLowerCase() == normalized && acc.isOnline) {
          acc.lastSeen = now;
        }
      }
      // Re-evaluates stale remote accounts so they drop off automatically after timeout.
      notifyListeners();
    });
  }

  void _stopPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  void setSession({
    required String email,
    required String role,
    String? userName,
  }) {
    _currentUserEmail = email.trim();
    _currentUserRole = role;
    if (userName != null && userName.trim().isNotEmpty) {
      _currentUserNameOverride = userName.trim();
    }
    setCurrentUserOnlineStatus(true);
    _startPresenceHeartbeat();
    notifyListeners();
  }

  void clearSession() {
    final previousEmail = _currentUserEmail;
    _currentUserEmail = '';
    _currentUserRole = AppConstants.roleAdministrator;
    _currentUserNameOverride = '';
    _stopPresenceHeartbeat();
    stopRealtimeSync();
    if (previousEmail.isNotEmpty) {
      final idx = _accounts.indexWhere(
        (a) => a.email.toLowerCase() == previousEmail.trim().toLowerCase(),
      );
      if (idx != -1) {
        _accounts[idx].isOnline = false;
        _accounts[idx].lastSeen = DateTime.now();
      }
      _db.setAccountOnlineStatus(email: previousEmail, isOnline: false);
    }
    notifyListeners();
  }

  void setCurrentUserOnlineStatus(bool online) {
    if (_currentUserEmail.isEmpty) return;
    final now = DateTime.now();
    final normalized = _currentUserEmail.trim().toLowerCase();
    for (final acc in _accounts) {
      if (acc.email.toLowerCase() == normalized) {
        acc.isOnline = online;
        acc.lastSeen = now;
      }
    }
    _db.setAccountOnlineStatus(email: normalized, isOnline: online);
    notifyListeners();
  }

  bool _hasAllowedDomain(String email) {
    return SupabaseDbService.isValidInstitutionalEmail(email);
  }

  /// Starts listening to real-time PostgreSQL changes on core tables.
  void startRealtimeSync() {
    if (_realtimeChannel != null) return;
    try {
      final client = SuperBaseConfiguration.client;
      _realtimeChannel = client
          .channel('lsrms-realtime-channel')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'students',
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'modules',
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'marks',
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'profiles',
            callback: (_) => _scheduleRealtimeRefresh(),
          )
          .subscribe();
    } catch (_) {}
  }

  void _scheduleRealtimeRefresh() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!_isSyncing) {
        syncFromSupabase(silent: true);
      }
    });
  }

  void stopRealtimeSync() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = null;
    final channel = _realtimeChannel;
    _realtimeChannel = null;
    if (channel != null) {
      try {
        SuperBaseConfiguration.client.removeChannel(channel);
      } catch (_) {}
    }
  }

  UserAccount? authenticate(String email, String password) {
    final normalizedEmail = email.trim().toLowerCase();
    if (!_hasAllowedDomain(normalizedEmail)) return null;

    for (final acc in _accounts) {
      if (acc.email.toLowerCase() == normalizedEmail &&
          acc.password == password &&
          acc.isActive) {
        return acc;
      }
    }
    return null;
  }

  Future<AuthResult> authenticateAsync(String email, String password) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!_hasAllowedDomain(normalizedEmail)) {
      return const AuthResult(
        error:
            'Only @limkokwing.admin.sl, @limkokwing.edu.sl, and @limkokwing.stu.sl accounts are allowed.',
      );
    }

    final remoteResult = await _db.authenticateAccount(
      email: normalizedEmail,
      password: password,
    );

    if (remoteResult.error != null) {
      return AuthResult(error: remoteResult.error);
    }

    final now = DateTime.now();

    if (remoteResult.account != null) {
      final remote = remoteResult.account!;
      final existingIndex = _accounts.indexWhere(
        (a) => a.email.toLowerCase() == normalizedEmail,
      );
      final syncedAccount = UserAccount(
        name: remote.name,
        email: remote.email,
        password: password,
        role: remote.role,
        linkedStudentId: remote.linkedStudentId,
        isActive: remote.isActive,
        isOnline: true,
        lastSeen: now,
      );
      if (existingIndex != -1) {
        _accounts[existingIndex] = syncedAccount;
      } else {
        _accounts.add(syncedAccount);
      }
      _currentUserNameOverride = syncedAccount.name;
      notifyListeners();
      return AuthResult(account: syncedAccount);
    }

    final local = authenticate(normalizedEmail, password);
    if (local != null) {
      local.isOnline = true;
      local.lastSeen = now;
      _currentUserNameOverride = local.name;
      return AuthResult(account: local);
    }

    final disabledMatch = _accounts.cast<UserAccount?>().firstWhere(
          (a) =>
              a?.email.toLowerCase() == normalizedEmail &&
              a?.password == password &&
              !(a?.isActive ?? true),
          orElse: () => null,
        );
    if (disabledMatch != null) {
      return const AuthResult(
        error: 'This account is disabled. Contact the Administrator.',
      );
    }

    return const AuthResult(error: 'Invalid email or password.');
  }

  Future<void> syncFromSupabase({bool silent = false}) async {
    if (_isSyncing) return;
    if (!silent) {
      _isSyncing = true;
      notifyListeners();
    } else {
      _isSyncing = true;
    }

    try {
      final snapshot = await _db.fetchAllData();
      if (snapshot == null) return;

      _modules
        ..clear()
        ..addAll(snapshot.modules);

      _students
        ..clear()
        ..addAll(snapshot.students);

      if (snapshot.accounts.isNotEmpty) {
        final now = DateTime.now();
        final merged = <UserAccount>[];
        for (final remoteAcc in snapshot.accounts) {
          final existing = _accounts.cast<UserAccount?>().firstWhere(
                (a) => a?.email.toLowerCase() == remoteAcc.email.toLowerCase(),
                orElse: () => null,
              );
          final isSelf = _currentUserEmail.isNotEmpty &&
              remoteAcc.email.toLowerCase() ==
                  _currentUserEmail.trim().toLowerCase();

          final resolvedOnline = isSelf ? true : remoteAcc.isOnline;
          final resolvedLastSeen = isSelf
              ? now
              : (remoteAcc.lastSeen ??
                  (remoteAcc.isOnline ? existing?.lastSeen : null));

          merged.add(
            UserAccount(
              name: remoteAcc.name,
              email: remoteAcc.email,
              password: remoteAcc.password.isNotEmpty
                  ? remoteAcc.password
                  : (existing?.password ?? ''),
              role: remoteAcc.role,
              linkedStudentId:
                  remoteAcc.linkedStudentId ?? existing?.linkedStudentId,
              isActive: remoteAcc.isActive,
              isOnline: resolvedOnline,
              lastSeen: resolvedLastSeen,
            ),
          );
        }

        final hasPrimaryAdmin = merged.any(
          (a) => a.email.toLowerCase() == AppConstants.adminEmail.toLowerCase(),
        );
        if (!hasPrimaryAdmin) {
          final localAdmin = _accounts.cast<UserAccount?>().firstWhere(
                (a) =>
                    a?.email.toLowerCase() ==
                    AppConstants.adminEmail.toLowerCase(),
                orElse: () => null,
              );
          if (localAdmin != null) {
            merged.insert(0, localAdmin);
          }
        }

        _accounts
          ..clear()
          ..addAll(merged);
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  bool addAccount({
    required String name,
    required String email,
    required String password,
    required String role,
    String? linkedStudentId,
    bool isActive = true,
  }) {
    if (!canManageAccounts) return false;
    if (role != AppConstants.roleLecturer && role != AppConstants.roleStudent) {
      return false;
    }
    if (!_hasAllowedDomain(email)) return false;

    final normalized = email.trim().toLowerCase();
    final exists = _accounts.any((a) => a.email.toLowerCase() == normalized);
    if (exists) return false;

    final account = UserAccount(
      name: name.trim(),
      email: email.trim().toLowerCase(),
      password: password,
      role: role,
      linkedStudentId: role == AppConstants.roleStudent &&
              linkedStudentId != null &&
              linkedStudentId.trim().isNotEmpty
          ? linkedStudentId.trim().toUpperCase()
          : null,
      isActive: isActive,
      isOnline: false,
    );

    _accounts.add(account);
    notifyListeners();

    _db.upsertAccount(
      name: account.name,
      email: account.email,
      password: account.password,
      role: account.role,
      linkedStudentId: account.linkedStudentId,
      isActive: account.isActive,
      isOnline: false,
    );
    return true;
  }

  bool updateAccountCredentials({
    required String currentEmail,
    String? newEmail,
    String? newPassword,
  }) {
    if (!canManageAccounts) return false;

    final targetIndex = _accounts.indexWhere(
      (a) => a.email.toLowerCase() == currentEmail.trim().toLowerCase(),
    );
    if (targetIndex == -1) return false;

    final acc = _accounts[targetIndex];
    if (acc.role == AppConstants.roleAdministrator) return false;

    final previousEmail = acc.email;

    if (newEmail != null && newEmail.trim().isNotEmpty) {
      if (!_hasAllowedDomain(newEmail)) return false;
      final candidate = newEmail.trim().toLowerCase();
      final conflict = _accounts.asMap().entries.any(
            (e) =>
                e.key != targetIndex && e.value.email.toLowerCase() == candidate,
          );
      if (conflict) return false;
      acc.email = newEmail.trim().toLowerCase();
    }

    if (newPassword != null && newPassword.isNotEmpty) {
      acc.password = newPassword;
    }

    notifyListeners();

    _db.updateAccount(
      previousEmail: previousEmail,
      name: acc.name,
      email: acc.email,
      password: acc.password,
      role: acc.role,
      linkedStudentId: acc.linkedStudentId,
      isActive: acc.isActive,
    );
    return true;
  }

  bool setLecturerAdminStatus({
    required String email,
    required bool makeAdmin,
  }) {
    if (!canManageAccounts) return false;
    if (email.trim().toLowerCase() == AppConstants.adminEmail.toLowerCase()) {
      return false;
    }

    final acc = _accounts.cast<UserAccount?>().firstWhere(
          (a) => a?.email.toLowerCase() == email.trim().toLowerCase(),
          orElse: () => null,
        );
    if (acc == null) return false;
    if (acc.role == AppConstants.roleStudent) return false;

    acc.role = makeAdmin
        ? AppConstants.roleAdministrator
        : AppConstants.roleLecturer;
    notifyListeners();

    _db.upsertAccount(
      name: acc.name,
      email: acc.email,
      password: acc.password,
      role: acc.role,
      linkedStudentId: acc.linkedStudentId,
      isActive: acc.isActive,
      isOnline: acc.isOnline,
    );
    return true;
  }

  bool promoteLecturerToAdmin(String email) {
    return setLecturerAdminStatus(email: email, makeAdmin: true);
  }

  bool setAccountActiveStatus({
    required String email,
    required bool isActive,
  }) {
    if (!canManageAccounts) return false;
    if (email.trim().toLowerCase() == AppConstants.adminEmail.toLowerCase()) {
      return false;
    }

    final acc = _accounts.cast<UserAccount?>().firstWhere(
          (a) => a?.email.toLowerCase() == email.trim().toLowerCase(),
          orElse: () => null,
        );
    if (acc == null) return false;

    acc.isActive = isActive;
    notifyListeners();

    _db.setAccountActiveStatus(
      email: acc.email,
      isActive: acc.isActive,
    );
    return true;
  }

  bool removeAccount(String email) {
    if (!canManageAccounts) return false;
    if (email.trim().toLowerCase() == AppConstants.adminEmail.toLowerCase()) {
      return false;
    }

    final acc = _accounts.cast<UserAccount?>().firstWhere(
          (a) => a?.email.toLowerCase() == email.trim().toLowerCase(),
          orElse: () => null,
        );
    if (acc == null) return false;

    _accounts.remove(acc);
    notifyListeners();

    _db.deleteAccount(acc.email);
    return true;
  }

  bool changeCurrentUserPassword({
    required String currentPassword,
    required String newPassword,
  }) {
    final acc = currentAccount;
    if (acc == null) return false;
    if (acc.password != currentPassword) return false;
    if (newPassword.isEmpty) return false;

    acc.password = newPassword;
    notifyListeners();

    _db.upsertAccount(
      name: acc.name,
      email: acc.email,
      password: acc.password,
      role: acc.role,
      linkedStudentId: acc.linkedStudentId,
      isActive: acc.isActive,
      isOnline: acc.isOnline,
    );
    return true;
  }

  void resetToSampleData() {
    _students.clear();
    _modules.clear();
    _accounts.clear();
    _seedInitialData();
    notifyListeners();
  }

  /// Minimal fallback seed: Admin + Lecturer + 2 sample students (Zeyad & Amani).
  void _seedInitialData() {
    _modules.clear();
    _modules.addAll([
      const Module(code: 'PROG202', name: 'Software Engineering', credits: 4),
      const Module(
          code: 'DBSY201', name: 'Database Management Systems', credits: 3),
      const Module(code: 'NETW203', name: 'Computer Networks', credits: 3),
      const Module(
          code: 'WEBD204', name: 'Web Application Development', credits: 3),
      const Module(code: 'MATH102', name: 'Discrete Mathematics', credits: 3),
    ]);

    _students.clear();
    _students.addAll([
      Student(
        studentId: '905000001',
        firstName: 'Zeyad',
        lastName: 'Elgabry',
        email: 'zeyad.elgabry@limkokwing.stu.sl',
        programme: 'BSc (Hons) Software Engineering',
        level: 'Year 2 - Semester 1',
        classCode: '12O3',
        marks: {
          'PROG202': 91,
          'DBSY201': 86,
        },
      ),
      Student(
        studentId: '905000002',
        firstName: 'Amani',
        lastName: 'Kamara',
        email: 'amani.kamara@limkokwing.stu.sl',
        programme: 'BSc (Hons) Software Engineering',
        level: 'Year 2 - Semester 1',
        classCode: '12O1',
        marks: {
          'PROG202': 84,
          'DBSY201': 78,
        },
      ),
    ]);

    _accounts.clear();
    _accounts.addAll([
      UserAccount(
        name: 'System Administrator',
        email: AppConstants.adminEmail,
        password: AppConstants.adminPassword,
        role: AppConstants.roleAdministrator,
      ),
      UserAccount(
        name: 'Course Lecturer',
        email: AppConstants.lecturerEmail,
        password: AppConstants.lecturerPassword,
        role: AppConstants.roleLecturer,
      ),
      for (final s in _students)
        UserAccount(
          name: s.fullName,
          email: s.resolvedEmail,
          password: AppConstants.studentPassword,
          role: AppConstants.roleStudent,
          linkedStudentId: s.studentId,
        ),
    ]);
  }

  Student? findStudent(String studentId) {
    final normalized = studentId.trim().toUpperCase();
    for (final student in _students) {
      if (student.studentId.toUpperCase() == normalized) {
        return student;
      }
    }
    return null;
  }

  Module? findModule(String code) {
    final normalized = code.trim().toUpperCase();
    for (final module in _modules) {
      if (module.code.toUpperCase() == normalized) {
        return module;
      }
    }
    return null;
  }

  bool addStudent(Student student) {
    if (!canManageStudentsAndModules) return false;
    if (findStudent(student.studentId) != null) {
      return false;
    }

    final resolvedEmail = student.resolvedEmail;
    final normalizedStudent = Student(
      studentId: student.studentId.trim().toUpperCase(),
      firstName: student.firstName.trim(),
      lastName: student.lastName.trim(),
      email: resolvedEmail,
      programme: student.programme,
      level: student.level,
      classCode: student.classCode.trim().toUpperCase(),
      marks: Map<String, double>.from(student.marks),
    );

    _students.add(normalizedStudent);

    final emailNormalized = resolvedEmail.toLowerCase();
    final hasAccount =
        _accounts.any((a) => a.email.toLowerCase() == emailNormalized);
    if (!hasAccount && _hasAllowedDomain(emailNormalized)) {
      final newAcc = UserAccount(
        name: normalizedStudent.fullName,
        email: resolvedEmail,
        password: AppConstants.studentPassword,
        role: AppConstants.roleStudent,
        linkedStudentId: normalizedStudent.studentId,
        isActive: true,
        isOnline: false,
      );
      _accounts.add(newAcc);
      _db.upsertAccount(
        name: newAcc.name,
        email: newAcc.email,
        password: newAcc.password,
        role: newAcc.role,
        linkedStudentId: newAcc.linkedStudentId,
        isActive: newAcc.isActive,
        isOnline: false,
      );
    }

    notifyListeners();

    _db.upsertStudent(normalizedStudent, emailOverride: resolvedEmail);
    return true;
  }

  bool deleteStudent(String studentId) {
    if (!canManageStudentsAndModules) return false;
    final normalizedId = studentId.trim().toUpperCase();
    final initialLen = _students.length;
    _students.removeWhere((s) => s.studentId.toUpperCase() == normalizedId);
    if (_students.length != initialLen) {
      notifyListeners();
      _db.deleteStudent(normalizedId);
      return true;
    }
    return false;
  }

  Future<bool> updateStudentClassAndLevel({
    required String studentId,
    required String newClassCode,
    required String newLevel,
  }) async {
    if (!canRecordMarks) return false;

    final student = findStudent(studentId);
    if (student == null) return false;

    final code = newClassCode.trim().toUpperCase();
    if (!Student.isValidClassCode(code)) return false;

    final trimmedLevel = newLevel.trim();
    student.classCode = code;
    student.level = trimmedLevel;
    notifyListeners();

    final rpcOk = await _db.updateStudentClassLevelRpc(
      studentId: student.studentId,
      classCode: code,
      level: trimmedLevel,
    );
    if (!rpcOk) {
      await _db.upsertStudent(student);
    }
    return true;
  }

  bool addModule(Module module) {
    if (!canManageStudentsAndModules) return false;
    if (findModule(module.code) != null) {
      return false;
    }

    final normalizedModule = Module(
      code: module.code.trim().toUpperCase(),
      name: module.name.trim(),
      credits: module.credits,
    );

    _modules.add(normalizedModule);
    notifyListeners();

    _db.upsertModule(normalizedModule);
    return true;
  }

  double? getExistingMark(String studentId, String moduleCode) {
    final student = findStudent(studentId);
    if (student == null) return null;
    return student.marks[moduleCode.trim().toUpperCase()];
  }

  bool recordMark({
    required String studentId,
    required String moduleCode,
    required double mark,
  }) {
    if (!canRecordMarks) return false;
    if (mark < 0 || mark > 100) return false;
    final student = findStudent(studentId);
    final module = findModule(moduleCode);
    if (student == null || module == null) return false;

    student.marks[module.code] = mark;
    notifyListeners();

    _db.upsertMark(
      studentId: student.studentId,
      moduleCode: module.code,
      score: mark,
    );
    return true;
  }

  List<Student> searchStudents(String query) {
    final source = visibleStudents;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return source;
    return source.where((s) {
      return s.fullName.toLowerCase().contains(q) ||
          s.studentId.toLowerCase().contains(q) ||
          s.classCode.toLowerCase().contains(q) ||
          s.programme.toLowerCase().contains(q);
    }).toList();
  }

  List<double> getModuleMarks(String moduleCode) {
    final code = moduleCode.trim().toUpperCase();
    final values = <double>[];
    for (final s in _students) {
      if (s.marks.containsKey(code)) {
        values.add(s.marks[code]!);
      }
    }
    return values;
  }

  double? getModuleAverage(String moduleCode) {
    final values = getModuleMarks(moduleCode);
    if (values.isEmpty) return null;
    final sum = values.fold<double>(0.0, (a, b) => a + b);
    return sum / values.length;
  }

  int get totalStudents => _students.length;
  int get totalModules => _modules.length;

  int get totalMarksRecorded {
    return _students.fold<int>(0, (sum, s) => sum + s.marks.length);
  }

  double get classAverage {
    final gradedStudents = _students.where((s) => s.hasMarks).toList();
    if (gradedStudents.isEmpty) return 0.0;
    final sum = gradedStudents.fold<double>(0.0, (a, s) => a + s.averageMark);
    return sum / gradedStudents.length;
  }

  double get highestStudentAverage {
    final graded = _students.where((s) => s.hasMarks).toList();
    if (graded.isEmpty) return 0.0;
    graded.sort((a, b) => b.averageMark.compareTo(a.averageMark));
    return graded.first.averageMark;
  }

  double get lowestStudentAverage {
    final graded = _students.where((s) => s.hasMarks).toList();
    if (graded.isEmpty) return 0.0;
    graded.sort((a, b) => a.averageMark.compareTo(b.averageMark));
    return graded.last.averageMark;
  }

  double get passRate {
    final graded = _students.where((s) => s.hasMarks).toList();
    if (graded.isEmpty) return 0.0;
    final passed =
        graded.where((s) => GradeCalculator.isPass(s.averageMark)).length;
    return (passed / graded.length) * 100.0;
  }

  Map<String, int> get gradeDistribution {
    final dist = <String, int>{
      'A': 0,
      'A-': 0,
      'B+': 0,
      'B': 0,
      'B-': 0,
      'C+': 0,
      'C': 0,
      'C-': 0,
      'D': 0,
      'F': 0,
    };
    for (final s in _students) {
      if (s.hasMarks) {
        final g = s.overallGrade;
        if (dist.containsKey(g)) {
          dist[g] = dist[g]! + 1;
        }
      }
    }
    return dist;
  }
}