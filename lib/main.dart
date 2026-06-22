import 'package:flutter/material.dart';
import 'login_page.dart';
import 'counter_page.dart';
import 'create_account_page.dart';
import 'home_page.dart';
import 'upload_video_page.dart';
import 'record_video_page.dart';
import 'analysis_page.dart';
import 'view_analysis_page.dart';
import 'profile_page.dart';
import 'team_catalog_page.dart';
import 'team_code_page.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'services/firebase_bootstrap.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: ".env");
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await configureFirebaseFirestore();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sports Video Analyzer',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const LoginPage(),
      routes: {
        // navigates to counter_page
        '/counter': (context) => const CounterPage(),
        '/create-account': (context) => const CreateAccountPage(),
        '/home': (context) => const HomePage(),
        '/upload-video': (context) => const UploadVideoPage(),
        '/record-video': (context) => const RecordVideoPage(),
        '/view-analysis': (context) => const ViewAnalysisPage(),
        '/profile': (context) => const ProfilePage(),
        '/team-catalog': (context) => const TeamCatalogPage(),
        '/team-code': (context) => const TeamCodePage(),
        '/analysis': (context) {
          final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
          return AnalysisPage(
            videoUrl: args?['video'] as String?,
            sessionType: args?['sessionType'] ?? 'Game',
          );
        },
      },
    );
  }
}
