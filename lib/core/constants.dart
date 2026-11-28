/// Application-wide constants and static lookup lists.
class AppConstants {
  AppConstants._();

  static const String appName = 'LSRMS';
  static const String appFullName =
      'Limkokwing Student Results Management System';
  static const String institution =
      'Limkokwing University of Creative Technology, Sierra Leone';
  static const String moduleCode = 'PROG 202 - Software Engineering';
  static const String appVersion = '1.0.2+3';
  static const String logoAssetPath = 'assets/app_icon.png';

  // Allowed institutional email domains
  static const String adminEmailDomain = '@limkokwing.admin.sl';
  static const String lecturerEmailDomain = '@limkokwing.edu.sl';
  static const String staffEmailDomain = '@limkokwing.edu.sl';
  static const String studentEmailDomain = '@limkokwing.stu.sl';
  static const String allowedEmailDomain = '@limkokwing.edu.sl';

  static const List<String> allowedDomains = [
    adminEmailDomain,
    lecturerEmailDomain,
    studentEmailDomain,
  ];

  // Default prototype accounts (also documented in README.md)
  static const String adminEmail = 'admin@limkokwing.admin.sl';
  static const String adminPassword = 'admin123';

  static const String lecturerEmail = 'lecturer@limkokwing.edu.sl';
  static const String lecturerPassword = 'lec123';

  static const String studentEmail = 'student@limkokwing.stu.sl';
  static const String studentPassword = 'stu123';

  // Roles
  static const String roleAdministrator = 'Administrator';
  static const String roleLecturer = 'Lecturer';
  static const String roleStudent = 'Student';

  static const List<String> userRoles = [
    roleAdministrator,
    roleLecturer,
    roleStudent,
  ];

  static const List<String> programmes = [
    'BSc (Hons) Software Engineering',
    'BSc (Hons) Information Technology',
    'BSc (Hons) Business Information Technology',
    'Associate Degree in Information Technology',
  ];

  static const List<String> academicLevels = [
    'Year 1 - Semester 1',
    'Year 1 - Semester 2',
    'Year 2 - Semester 1',
    'Year 2 - Semester 2',
    'Year 3 - Semester 1',
    'Year 3 - Semester 2',
    'Year 4 - Semester 1',
    'Year 4 - Semester 2',
  ];

  // Class code structure: [Semester][Year]O[Section] (e.g., 12O3)
  static const List<String> semesters = ['1', '2'];
  static const List<String> studyYears = ['1', '2', '3', '4'];
  static const List<String> classSections = ['O1', 'O2', 'O3', 'O4', 'O5'];
}