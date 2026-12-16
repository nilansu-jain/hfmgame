import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gaanap_admin_new/config/routes/routes_name.dart';
import 'package:gaanap_admin_new/res/images/images.dart';
import 'package:gaanap_admin_new/services/storage/local_storage.dart';
import 'package:gaanap_admin_new/utils/enums.dart';

import '../../bloc/event/event_bloc.dart';
import '../../config/app_url.dart';
import '../../main.dart';
import '../../utils/Utils.dart';

class GameLoading extends StatefulWidget {
  final String hostid;
  final String gameid;

  const GameLoading({Key? key,
  required this.gameid,
  required this.hostid}) : super(key: key);

  @override
  State<GameLoading> createState() => _GameLoadingState();
}


class _GameLoadingState extends State<GameLoading> {
  late FirebaseDatabase db1;
  late DatabaseReference dbref;

  StreamSubscription<DatabaseEvent>? dbSub;
  final LocalStorage localStorage = LocalStorage();

  bool _isNavigating = false;
  bool _clipScreenReceived = false;
  bool _gameDataReady = false;
  bool _initializing = false;

  @override
  void initState() {
    super.initState();

    _initializeFirebaseListener();
  }

  Future<void> _initializeFirebaseListener() async {
    try {
      await localStorage.addData("game_status", "loading");

      if (!mounted) return;

      db1 = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: AppUrl.firebaseUrl,
      );

      dbref = db1.ref(AppUrl.fireDatabaseName);

      dbSub = dbref.onValue.listen(
            (event) {
          if (!mounted || _isNavigating) return;

          final data = event.snapshot.value;

          if (data is! Map) return;

          final gameActivated = data["gameActivated"];
          final clipscreen = data["globalClipScreenChange"];

          debugPrint("GAME LOADING: Firebase update received");

          if (gameActivated == null) {
            _navigateToLogout();
            return;
          }

          if (clipscreen != null) {
            _navigateToGame();
          }
        },
        onError: (error) {
          debugPrint("Firebase listener error: $error");
        },
      );
    } catch (error, stackTrace) {
      debugPrint("GameLoading initialization error: $error");
      debugPrintStack(stackTrace: stackTrace);
    }
  }


  void _navigateToGame() {
    if (!mounted || _isNavigating) return;

    _isNavigating = true;

    final subscription = dbSub;
    dbSub = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    Navigator.of(context).pushNamedAndRemoveUntil(
      RoutesName.gameScreen,
          (route) => false,
      arguments: {
        "game_id": widget.gameid,
        "host_id": widget.hostid,
      },
    );
  }

  void _navigateToLogout() {
    if (!mounted || _isNavigating) return;

    _isNavigating = true;

    final subscription = dbSub;
    dbSub = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    logout(context);
  }

  @override
  void dispose() {
    final subscription = dbSub;
    dbSub = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<EventBloc, EventState>(
      listener: (context, state) {
        if (state.gameDataStatus == EventStatus.completed) {
          debugPrint("Game data loaded successfully");

          _gameDataReady = true;
          _navigateToGame();
        }

        if (state.gameDataStatus == EventStatus.error) {
          debugPrint("Game data loading failed: ${state.gameDataMessage}");
          showToast("Unable to load game data. Please try again.");
        }
      },
      child: Scaffold(
        body: Container(
          alignment: Alignment.center,
          height: MediaQuery.of(context).size.height,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.bottomCenter,
                child: Image.asset(
                  AppImages.background,
                  fit: BoxFit.fill,
                  height: MediaQuery.of(context).size.height * .58,
                  width: MediaQuery.of(context).size.width,
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 50),
                  const Center(child: Text(
                    "Welcome to \n HFMGame!",
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  )),
                  const Spacer(),
                  const Spacer(),
                  const Text(
                    "Please wait ....",
                    style: TextStyle(
                      color: Colors.lightBlue,
                      fontSize: 20,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    "The game will start soon!",
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w300,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 50),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
