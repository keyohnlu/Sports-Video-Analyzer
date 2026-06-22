import 'dart:async' show TimeoutException;

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'services/user_storage.dart';
import 'services/team_code_generator.dart';
import 'services/account_profile_storage.dart';
import 'services/team_storage.dart';
import 'services/firestore_retry.dart';
import 'services/pending_team_sync.dart';
import 'team_code_page.dart';

class CreateAccountPage extends StatefulWidget {
  const CreateAccountPage({super.key});

  @override
  State<CreateAccountPage> createState() => _CreateAccountPageState();
}

class _CreateAccountPageState extends State<CreateAccountPage> {
  String? _selectedRole;
  bool _showCoachCredentials = false;
  bool _showPlayerCredentials = false;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _playerTeamCodeController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  final _auth = FirebaseAuth.instance;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _playerTeamCodeController.dispose();
    super.dispose();
  }

  void _continueWithRole() {
    if (_selectedRole == null) {
      return;
    }

    if (_selectedRole == 'Coach') {
      setState(() {
        _showCoachCredentials = true;
        _showPlayerCredentials = false;
      });
      return;
    }

    if (_selectedRole == 'Player') {
      setState(() {
        _showPlayerCredentials = true;
        _showCoachCredentials = false;
      });
    }
  }

  void _backToRoleSelection() {
    setState(() {
      _showCoachCredentials = false;
      _showPlayerCredentials = false;
    });
  }

  /// Writes both team and coach profile to Firestore.
  /// If either write fails, queue a pending sync and return false.
  Future<bool> _createTeamInCloudOrQueueLocal({
    required User newUser,
    required String email,
    required String teamCode,
  }) async {
    try {
      await TeamStorage.createTeam(
        teamCode: teamCode,
        coachUid: newUser.uid,
        coachEmail: email,
      );
      await AccountProfileStorage.registerCoach(
        uid: newUser.uid,
        email: email,
        teamCode: teamCode,
      );
      await PendingTeamSync.clear();
      return true;
    } catch (_) {
      await PendingTeamSync.save(
        teamCode: teamCode,
        coachUid: newUser.uid,
        coachEmail: email,
      );
      // Account is already signed in here, so try one immediate cloud sync.
      final syncedNow = await PendingTeamSync.trySyncToFirestore();
      if (syncedNow) {
        return true;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Your team code is saved on this device, but cloud sync is pending. '
              'The app will keep retrying and this clears once Firestore has your team/profile.',
            ),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 10),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _createTeam() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (email.isEmpty || password.isEmpty || confirmPassword.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill in all fields'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (password != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Passwords do not match'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 6 characters'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    User? newUser;
    var coachSessionFinished = false;
    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user != null) {
        newUser = userCredential.user!;
        try {
          await newUser.getIdToken(true).timeout(const Duration(seconds: 12));
        } on TimeoutException {
          // Account exists; a stuck token round-trip must not block the flow.
        }
        final teamCode = generateTeamCode();
        final cloudWriteOk = await _createTeamInCloudOrQueueLocal(
          newUser: newUser,
          email: email,
          teamCode: teamCode,
        );

        await UserStorage.setEmail(email);
        await UserStorage.setDateJoined(DateTime.now());
        await UserStorage.setUserRole('Coach');
        await UserStorage.setTeamCode(teamCode);
        coachSessionFinished = true;

        if (mounted) {
          Navigator.pushReplacementNamed(
            context,
            '/team-code',
            arguments: TeamCodePageArgs(
              teamCode: teamCode,
              cloudSyncPending: !cloudWriteOk,
            ),
          );
        }
      }
    } on FirebaseAuthException catch (e) {
      String errorMessage = 'Account creation failed. Please try again.';

      if (e.code == 'weak-password') {
        errorMessage = 'The password provided is too weak.';
      } else if (e.code == 'email-already-in-use') {
        errorMessage = 'An account already exists with this email.';
      } else if (e.code == 'invalid-email') {
        errorMessage = 'Invalid email address.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (newUser != null && !coachSessionFinished) {
        try {
          await newUser.delete();
        } catch (_) {}
      }
      if (mounted) {
        final message = e is StateError
            ? e.message
            : e is FirebaseException
                ? userMessageForFirebaseException(e)
                : e is TimeoutException
                    ? 'The connection timed out. Check your network and try again.'
                    : 'An error occurred: ${e.toString()}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _createPlayerAccount() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;
    final teamCode = TeamStorage.normalizeCode(_playerTeamCodeController.text);

    if (email.isEmpty || password.isEmpty || confirmPassword.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill in email and password'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (teamCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid team code'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (password != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Passwords do not match'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 6 characters'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    User? newUser;
    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user != null) {
        newUser = userCredential.user!;
        await newUser.getIdToken(true);
        final teamExists = await TeamStorage.teamExists(teamCode);
        if (!teamExists) {
          await newUser.delete();
          newUser = null;
          throw StateError(
            'Team code not found. Ask your coach for a valid code.',
          );
        }

        await TeamStorage.addPlayerToTeam(
          teamCode: teamCode,
          playerUid: newUser.uid,
          playerEmail: email,
        );

        try {
          await AccountProfileStorage.registerPlayer(
            uid: newUser.uid,
            email: email,
            teamCode: teamCode,
          );
        } catch (_) {
          // Best-effort profile row; team membership was already written.
        }

        await UserStorage.setEmail(email);
        await UserStorage.setDateJoined(DateTime.now());
        await UserStorage.setUserRole('Player');
        await UserStorage.setTeamCode(teamCode);

        if (mounted) {
          Navigator.pushReplacementNamed(context, '/home');
        }
      }
    } on FirebaseAuthException catch (e) {
      String errorMessage = 'Account creation failed. Please try again.';

      if (e.code == 'weak-password') {
        errorMessage = 'The password provided is too weak.';
      } else if (e.code == 'email-already-in-use') {
        errorMessage = 'An account already exists with this email.';
      } else if (e.code == 'invalid-email') {
        errorMessage = 'Invalid email address.';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on FirebaseException catch (e) {
      if (newUser != null) {
        try {
          await newUser.delete();
        } catch (_) {
          // Best-effort rollback
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(userMessageForFirebaseException(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (newUser != null) {
        try {
          await newUser.delete();
        } catch (_) {
          // Best-effort rollback
        }
      }
      if (mounted) {
        final message = e is StateError
            ? e.message
            : 'An error occurred: ${e.toString()}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showCredentials =
        _showCoachCredentials || _showPlayerCredentials;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Account'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        leading: showCredentials
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _backToRoleSelection,
              )
            : null,
        automaticallyImplyLeading: !showCredentials,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: _showCoachCredentials
            ? _CoachCredentialsForm(
                emailController: _emailController,
                passwordController: _passwordController,
                confirmPasswordController: _confirmPasswordController,
                obscurePassword: _obscurePassword,
                obscureConfirmPassword: _obscureConfirmPassword,
                isLoading: _isLoading,
                onTogglePasswordVisibility: () {
                  setState(() {
                    _obscurePassword = !_obscurePassword;
                  });
                },
                onToggleConfirmPasswordVisibility: () {
                  setState(() {
                    _obscureConfirmPassword = !_obscureConfirmPassword;
                  });
                },
                onCreateTeam: _createTeam,
              )
            : _showPlayerCredentials
                ? _PlayerCredentialsForm(
                    emailController: _emailController,
                    passwordController: _passwordController,
                    confirmPasswordController: _confirmPasswordController,
                    teamCodeController: _playerTeamCodeController,
                    obscurePassword: _obscurePassword,
                    obscureConfirmPassword: _obscureConfirmPassword,
                    isLoading: _isLoading,
                    onTogglePasswordVisibility: () {
                      setState(() {
                        _obscurePassword = !_obscurePassword;
                      });
                    },
                    onToggleConfirmPasswordVisibility: () {
                      setState(() {
                        _obscureConfirmPassword = !_obscureConfirmPassword;
                      });
                    },
                    onCreateAccount: _createPlayerAccount,
                  )
                : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Choose your account type',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16.0),
                  _RoleOptionTile(
                    title: 'Coach',
                    icon: Icons.sports,
                    isSelected: _selectedRole == 'Coach',
                    onTap: () {
                      setState(() {
                        _selectedRole = 'Coach';
                      });
                    },
                  ),
                  const SizedBox(height: 16.0),
                  _RoleOptionTile(
                    title: 'Player',
                    icon: Icons.person,
                    isSelected: _selectedRole == 'Player',
                    onTap: () {
                      setState(() {
                        _selectedRole = 'Player';
                      });
                    },
                  ),
                  const SizedBox(height: 24.0),
                  ElevatedButton(
                    onPressed: _selectedRole == null ? null : _continueWithRole,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    child: const Text('Continue'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PlayerCredentialsForm extends StatelessWidget {
  const _PlayerCredentialsForm({
    required this.emailController,
    required this.passwordController,
    required this.confirmPasswordController,
    required this.teamCodeController,
    required this.obscurePassword,
    required this.obscureConfirmPassword,
    required this.isLoading,
    required this.onTogglePasswordVisibility,
    required this.onToggleConfirmPasswordVisibility,
    required this.onCreateAccount,
  });

  final TextEditingController emailController;
  final TextEditingController passwordController;
  final TextEditingController confirmPasswordController;
  final TextEditingController teamCodeController;
  final bool obscurePassword;
  final bool obscureConfirmPassword;
  final bool isLoading;
  final VoidCallback onTogglePasswordVisibility;
  final VoidCallback onToggleConfirmPasswordVisibility;
  final VoidCallback onCreateAccount;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            hintText: 'Enter your email',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.email),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: passwordController,
          obscureText: obscurePassword,
          decoration: InputDecoration(
            labelText: 'Password',
            hintText: 'Enter your password',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock),
            suffixIcon: IconButton(
              icon: Icon(
                obscurePassword ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: onTogglePasswordVisibility,
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: confirmPasswordController,
          obscureText: obscureConfirmPassword,
          decoration: InputDecoration(
            labelText: 'Confirm Password',
            hintText: 'Confirm your password',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(
                obscureConfirmPassword
                    ? Icons.visibility
                    : Icons.visibility_off,
              ),
              onPressed: onToggleConfirmPasswordVisibility,
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: teamCodeController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Team code',
            hintText: "Enter your coach's team code",
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.groups_outlined),
          ),
        ),
        const SizedBox(height: 24.0),
        ElevatedButton(
          onPressed: isLoading ? null : onCreateAccount,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          child: isLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Text('Create Account'),
        ),
      ],
    );
  }
}

class _CoachCredentialsForm extends StatelessWidget {
  const _CoachCredentialsForm({
    required this.emailController,
    required this.passwordController,
    required this.confirmPasswordController,
    required this.obscurePassword,
    required this.obscureConfirmPassword,
    required this.isLoading,
    required this.onTogglePasswordVisibility,
    required this.onToggleConfirmPasswordVisibility,
    required this.onCreateTeam,
  });

  final TextEditingController emailController;
  final TextEditingController passwordController;
  final TextEditingController confirmPasswordController;
  final bool obscurePassword;
  final bool obscureConfirmPassword;
  final bool isLoading;
  final VoidCallback onTogglePasswordVisibility;
  final VoidCallback onToggleConfirmPasswordVisibility;
  final VoidCallback onCreateTeam;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            hintText: 'Enter your email',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.email),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: passwordController,
          obscureText: obscurePassword,
          decoration: InputDecoration(
            labelText: 'Password',
            hintText: 'Enter your password',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock),
            suffixIcon: IconButton(
              icon: Icon(
                obscurePassword ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: onTogglePasswordVisibility,
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        TextField(
          controller: confirmPasswordController,
          obscureText: obscureConfirmPassword,
          decoration: InputDecoration(
            labelText: 'Confirm Password',
            hintText: 'Confirm your password',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(
                obscureConfirmPassword
                    ? Icons.visibility
                    : Icons.visibility_off,
              ),
              onPressed: onToggleConfirmPasswordVisibility,
            ),
          ),
        ),
        const SizedBox(height: 24.0),
        ElevatedButton(
          onPressed: isLoading ? null : onCreateTeam,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          child: isLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Text('Create Team'),
        ),
      ],
    );
  }
}

class _RoleOptionTile extends StatelessWidget {
  const _RoleOptionTile({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).dividerColor,
            width: isSelected ? 2 : 1,
          ),
          color: isSelected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle,
                color: Theme.of(context).colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}
