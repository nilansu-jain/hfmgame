
import 'package:flutter/cupertino.dart';
import 'package:gaanap_admin_new/config/routes/routes_name.dart';
import 'package:gaanap_admin_new/services/session_controller/session_controller.dart';

class SplashServices {
  Future<void> isLogin(BuildContext context) async {
    debugPrint("SPLASH: Checking saved session...");

    try {
      await SessionController().getUserPreference();

      if (!context.mounted) return;

      final isLoggedIn = SessionController().isLogin;
      debugPrint("SPLASH: Session loaded. isLogin = $isLoggedIn");

      if (isLoggedIn) {
        final userModel = SessionController().userModel;
        final gameCode = userModel.user?.gameCode ?? "";

        debugPrint("SPLASH: Game code = $gameCode");

        if (gameCode.toLowerCase() == 'radio') {
          debugPrint("SPLASH: Navigating to radio playlist");

          Navigator.pushNamedAndRemoveUntil(
            context,
            RoutesName.radioPlaylistScreen,
                (route) => false,
          );
          return;
        }

        await Future.delayed(const Duration(seconds: 3));

        if (!context.mounted) return;

        debugPrint("SPLASH: Navigating to event details");

        Navigator.pushNamedAndRemoveUntil(
          context,
          RoutesName.eventDetailScreen,
              (route) => false,
        );
      } else {
        await Future.delayed(const Duration(seconds: 3));

        if (!context.mounted) return;

        debugPrint("SPLASH: Navigating to login");

        Navigator.pushNamedAndRemoveUntil(
          context,
          RoutesName.loginScreen,
              (route) => false,
        );
      }
    } catch (error, stackTrace) {
      debugPrint("SPLASH ERROR: $error");
      debugPrintStack(stackTrace: stackTrace);

      if (!context.mounted) return;

      Navigator.pushNamedAndRemoveUntil(
        context,
        RoutesName.loginScreen,
            (route) => false,
      );
    }
  }
}
