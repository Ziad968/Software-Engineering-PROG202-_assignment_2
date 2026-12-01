# 🎓 LSRMS — Limkokwing Student Results Management System

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%20(APK)-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white)

A modern **Android Mobile Application (APK)** built with **Flutter** and powered by **Supabase**. **LSRMS** is designed specifically for smartphones to streamline student results management, module tracking, automated grade/GPA calculation, and role-based academic workflows.

---

## 🎯 1. Problem Statement & Background
As students at **Limkokwing University**, we observed several everyday challenges in managing and accessing academic results—such as delayed access to module marks and GPA calculations, fragmented grade-recording workflows, and the lack of a unified mobile experience connecting administrators, lecturers, and students.

**LSRMS** solves these challenges through a dedicated **mobile application** that can be installed directly via **APK** on Android devices, giving every user instant, role-specific access to academic records anytime and anywhere.

---

## 👥 2. Team Members

| # | Name | Student ID |
|---|---|---|
| 1 | [Enter Member 1 Name] | [Enter Student ID] |
| 2 | [Enter Member 2 Name] | [Enter Student ID] |
| 3 | [Enter Member 3 Name] | [Enter Student ID] |
| 4 | [Enter Member 4 Name] | [Enter Student ID] |
| 5 | [Enter Member 5 Name] | [Enter Student ID] |

---

## 📱 3. App Screenshots
> *Tip: Place your mobile screenshots inside a `screenshots/` folder in the repository root to display them below.*

| Login Screen | Dashboard | Academic Summary | Manage Accounts |
| :---: | :---: | :---: | :---: |
| <img src="screenshots/login.png" width="200" alt="Login Screen"/> | <img src="screenshots/dashboard.png" width="200" alt="Dashboard"/> | <img src="screenshots/summary.png" width="200" alt="Summary"/> | <img src="screenshots/accounts.png" width="200" alt="Manage Accounts"/> |

---

## ✨ 4. Key Features
- 📊 **Role-Aware Mobile Dashboard:** Displays live academic statistics, quick actions tailored to the signed-in role, and an immediate overview of student records.
- 🔎 **Student Directory & Instant Search:** Searchable list of students by name, student ID, or academic programme with detailed individual mark breakdowns.
- 📚 **Module Management:** Lists registered modules with credit hours, automatically calculated class averages (or personal marks for students), and color-coded grade badges (`GradeChip`).
- 🧮 **Built-in Grade & GPA Calculator:** Automatically converts raw marks into standardized letter grades (`GradeCalculator`), calculates module averages, and computes each student's estimated **GPA** in real time.
- 📈 **Academic Summary & Analytics:**
  - **For Administrators & Lecturers:** Overall class average, pass rate, highest/lowest student averages, and a visual **Grade Distribution** chart.
  - **For Students:** Personal academic standing, overall average, estimated GPA, graded module count, and overall grade.
- 🔄 **Pull-to-Refresh & Cloud Sync:** Smooth `RefreshIndicator` across all core mobile screens combined with a one-tap **Sync** button in the top app bar.

---

## 🔐 5. Roles & Permissions
The mobile app enforces strict role-based access control to ensure security and data integrity:

- 🛡️ **Administrator:**
  - **Can:** Manage user accounts (create lecturer accounts, update credentials, delete accounts, promote/demote lecturers to administrators), register students and modules, record marks, view class analytics, and monitor online/offline account status.
- 👨‍🏫 **Lecturer:**
  - **Can:** Browse all students and modules, record and update student marks, and inspect class summaries and grade distributions.
  - **Cannot:** Access the **Manage Accounts** screen or modify user roles and login credentials.
- 🎓 **Student:**
  - **Can:** View their own recorded marks per module, personal average, overall grade, academic standing, and estimated GPA.
  - **Cannot:** Add students or modules, record or edit marks, view other students' records, or manage accounts (*strictly read-only access*).

---

## ☁️ 6. Cloud Database Architecture (Supabase)
We integrated **Supabase** as our cloud database backend so academic records are never trapped on a single local phone:
- 🌍 **Anytime, Anywhere Mobile Access:** Any authorized user can sign in from their smartphone and access up-to-date data whenever an internet connection is available.
- 🗄️ **Centralized Cloud Storage:** Securely persists user accounts, student profiles, modules, and recorded marks in the cloud.
- ⚡ **Seamless Synchronization:** Combines real-time updates with manual syncing (`syncFromSupabase`) so changes made on one phone reflect immediately on other devices.

---

## 🚀 7. Installation & Mobile Setup (Flutter & APK)

### Prerequisites
- **Flutter SDK** installed and configured (for building from source)
- **Android Smartphone** (Android 6.0+) or Android Emulator with an active internet connection

### Option A: Install via APK on Android
1. Download or build the release APK file:
   ```bash
   flutter build apk --release
   ```
2. Locate the generated APK at:
   ```text
   build/app/outputs/flutter-apk/app-release.apk
   ```
3. Transfer the `.apk` file to your Android phone and install it (enable *"Install from Unknown Sources"* if prompted).

### Option B: Run from Source (Flutter)
1. Clone the repository and enter the project directory:
   ```bash
   git clone <your-repository-url>
   cd <project-folder>
   ```
2. Install Flutter dependencies:
   ```bash
   flutter pub get
   ```
3. Verify that internet permission is declared in `android/app/src/main/AndroidManifest.xml`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```
4. Run the app on a connected phone or emulator:
   ```bash
   flutter run
   ```

---

## 🧭 8. Quick Usage Guide
1. **Sign In:** Open the app on your phone and log in using an **Administrator**, **Lecturer**, or **Student** account.
2. **Navigate Tabs:** Switch smoothly between **Home**, **Students**, **Modules**, and **Summary** from the bottom navigation bar.
3. **Sync Anytime:** Pull down on any screen or tap the **Sync** icon in the top bar to fetch the latest records from Supabase.