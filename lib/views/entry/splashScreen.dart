import 'dart:ui';

import 'package:flutter/material.dart';
import '../../constants/colorsConstants.dart';
import '../../utils/snapPeRoutes.dart';
import '../../utils/snapPeUI.dart';
import '../../helper/SharedPrefsHelper.dart';

import '../../constants/styleConstants.dart';
import 'package:shared_preferences/shared_preferences.dart';   // ✅ ADD THIS

class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _isLogin = false;

  Future<bool> _checkForcedLogout() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    bool forced = prefs.getBool("force_logout") ?? false;

    if (forced) {
      print("🚫 Forced logout detected. Blocking auto-login…");

      prefs.remove("force_logout");

      Navigator.pushReplacementNamed(context, SnapPeRoutes.loginRoute);

      return true;   // ✅ tell initState() that forced logout happened
    }

    return false;     // ✅ no forced logout → continue normal flow
  }

  // STEP 2 — normal auto-login
  _checkLogin() async {
    await Future.delayed(Duration(seconds: 1));
    SharedPrefsHelper().init();
    _isLogin = await SharedPrefsHelper().getLoginStatus();

    print("Is Login from splash screen- $_isLogin");

    if (_isLogin) {
      Navigator.pushReplacementNamed(context, SnapPeRoutes.homeRoute);
    } else {
      Navigator.pushReplacementNamed(context, SnapPeRoutes.loginRoute);
    }
  }

  @override
  void initState() {
    super.initState();

    _checkForcedLogout().then((forced) {
      if (!forced) {
        // Only run login check if NOT forced logout
        _checkLogin();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPrimaryColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              height: 100,
              width: 100,
              child: Container(
                child: Stack(
                  children: [
                    Opacity(
                        child: Image.asset("assets/icon/logo.png",
                            color: Colors.white),
                        opacity: 0.08),
                    ClipRect(
                        child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0),
                            child: Image.asset("assets/icon/logo.png",
                                fit: BoxFit.cover))),
                  ],
                ),
              ),
            ),
            SizedBox(height: 5),
          ],
        ),
      ),
    );
  }
}