import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:auto_size_text/auto_size_text.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gaanap_admin_new/config/routes/routes_name.dart';
import 'package:gaanap_admin_new/models/get_clip_info_model.dart';
import 'package:gaanap_admin_new/models/get_game_data_model.dart';
import 'package:gaanap_admin_new/models/user/user_model.dart';
import 'package:gaanap_admin_new/res/color/colors.dart';
import 'package:gaanap_admin_new/res/images/images.dart';
import 'package:gaanap_admin_new/services/session_controller/session_controller.dart';
import 'package:gaanap_admin_new/utils/Utils.dart';
import 'package:gaanap_admin_new/utils/enums.dart';
import 'package:gaanap_admin_new/views/gamebegain/widgets/graph.dart';
import 'package:gaanap_admin_new/views/gamebegain/widgets/textthumbshape.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:translator/translator.dart';

import '../../bloc/event/event_bloc.dart';
import '../../config/app_url.dart';
import '../../main.dart';
import '../../services/storage/local_storage.dart';

class GameScreen extends StatefulWidget {
  final String gameid;
  final String hostid;
  const GameScreen({Key? key,
  required this.gameid,
  required this.hostid}) : super(key: key);

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late EventBloc _eventBloc;
  late FirebaseDatabase db1;
  late DatabaseReference dbref;
  var fireData;
  GetGameDataModel gameDataModel = GetGameDataModel();
  Clip currentClip = Clip();
  int currentClipScore = 0;
  UserModel userModel = UserModel();

  double current = 0; // Start from 20 seconds
  Timer? timer;
  Color sliderColor = AppColors.timerInitial;
  bool isPaused = false;

  int selectedOption = 0;
  bool performAnswer = false;


  bool showResult = false;
  bool showScore = false;

  int clipScore = 0;
  int totalUserScore = 0;
  int totalScore = 0;
  int currentClipScoreEarn = 0;
  String answerPerform = "wrong";
  String name = '';

  List<int> playerValues = [];

  int totalPlayers = 0;
  int currentRanking = 0;
  bool showRanking = false;

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<DatabaseEvent>? dbSub;

  bool _isInitializing = true;
  bool _initializationStarted = false;
  String? _initializationError;

  LocalStorage localStorage = LocalStorage();

  Option? correctAnswerOb = Option();



  int? _activeClipId;
  int? _answeredClipId;
  int? _lastHandledPlayTransitionId;
  int _clipGeneration = 0;

  bool _isLoadingClip = false;
  bool _isShowingResultForCurrentClip = false;

  bool _isNavigatingToFinalScoreboard = false;
  int? _resultShownForClipId;

  // 50:50 lifeline state (usable twice per game).
  static const int _maxFiftyFiftyUses = 2;
  int _fiftyFiftyUsesLeft = _maxFiftyFiftyUses;
  bool _fiftyFiftyUsedForCurrentClip = false;
  bool _fiftyFiftyAppliedForCurrentClip = false;
  final Set<int> _eliminatedOptionNumbers = <int>{};

  // Hindi/English toggle for the 4 answer options only (default: English).
  bool _showHindi = false;
  bool _isTranslatingOptions = false;
  final GoogleTranslator _translator = GoogleTranslator();
  final Map<String, String> _hindiOptionCache = <String, String>{};

  @override
  void initState() {
    super.initState();
    _initializeGame();
  }


  Future<void> _initializeGame() async {
    if (_initializationStarted) return;

    _initializationStarted = true;

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _initializationError = null;
      });
    }

    try {
      await getGameData();

      if (!mounted) return;

      userModel = SessionController().userModel;

      if (!mounted) return;

      db1 = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: AppUrl.firebaseUrl,
      );

      dbref = db1.ref(AppUrl.fireDatabaseName);

      _eventBloc = EventBloc(eventRepository: getit());

      if (!mounted) return;

      await dbSub?.cancel();
      dbSub = null;

      _startFirebaseListener();

    } catch (error, stackTrace) {
      debugPrint("Game initialization failed: $error");
      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        setState(() {
          _initializationError = "Unable to initialize the game.";
        });
      }
    } finally {
      _initializationStarted = false;

      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    }
  }

  void _startFirebaseListener() {
    dbSub = dbref.onValue.listen(
          (event) async {
        if (!mounted) return;

        final rawData = event.snapshot.value;

        if (rawData is! Map) {
          return;
        }

        fireData = Map<dynamic, dynamic>.from(rawData);

        debugPrint("🔥 REALTIME DATA: $fireData");

        final clipScreenRaw = fireData["globalClipScreenChange"];
        final globalShowCumulativeScore =
        fireData["globalShowCumulativeScore"];
        final globalClipScoreboard =
        fireData["globalClipScoreboard"];
        final globalFinalScoreboard =
        fireData["globalFinalScoreboard"];
        final currentClipScore =
        fireData["currentClipScore"];

        /*
       * 1. Game has ended / final scoreboard is ready.
       */

        if (globalFinalScoreboard is Map &&
            globalFinalScoreboard["data"] != null) {
          // await _player.pause();

          await _showFinalScoreboard();
          return;
        }

        /*
       * 2. No active clip screen.
       */
        if (clipScreenRaw is! Map || clipScreenRaw["data"] is! Map) {
          // await _player.pause();

          if (fireData["gameActivated"] == null) {
            await _handleGameEnded();
          }
          return;
        }

        final clipScreen = Map<dynamic, dynamic>.from(
          clipScreenRaw["data"] as Map,
        );

        final clipId = int.tryParse(
          clipScreen["clip_id"]?.toString() ?? "",
        );

        if (clipId == null) {
          // await _player.pause();

          debugPrint(
            "Invalid Firebase clip_id: ${clipScreen["clip_id"]}",
          );
          return;
        }

        debugPrint(
          "Firebase state => "
              "clipId=$clipId, "
              "activeClip=$_activeClipId, "
              "resultShown=$_resultShownForClipId",
        );

        /*
       * 3. Scoreboard branch.
       *
       * Keeps your current logic:
       * globalClipScoreboard.data has player data containing clip_id.
       */
        final scoreMap = _parseScoreboard(globalClipScoreboard);
        final scoreboardClipId = _getScoreboardClipId(scoreMap);

        if (scoreMap.isNotEmpty &&
            scoreboardClipId != null &&
            scoreboardClipId == clipId) {
          // await _player.pause();

          debugPrint("Handling scoreboard for clip=$clipId");

          calculatePlayersAndRanking(
            scoreMap,
            clipId.toString(),
          );

          final cumulativeClipId = _getCumulativeScoreClipId(
            globalShowCumulativeScore,
          );

          if (mounted) {
            setState(() {
              showRanking = cumulativeClipId == clipId;
            });
          }

          return;
        }

        /*
       * 4. Current clip result / option graph branch.
       *
       * Keeps your existing condition but protects against showing
       * the same result many times during repeated Firebase events.
       */
        final currentScoreClipId = _getCurrentClipScoreId(
          currentClipScore,
        );

        if (currentScoreClipId != null &&
            currentScoreClipId == clipId) {
          // await _player.pause();

          debugPrint("Handling currentClipScore result for clip=$clipId");

          await _showResultForClip(clipId);
          return;
        }

        /*
       * 5. Normal play branch.
       *
       * This only starts/restarts a clip when required.
       * It does NOT restart the same clip every time Firebase updates.
       */
        await _startClipOnlyIfNeeded(clipId);
      },
      onError: (error, stackTrace) {
        debugPrint("Firebase listener error: $error");
      },
    );
  }
  Future<void> _showFinalScoreboard() async {
    if (_isNavigatingToFinalScoreboard) {
      return;
    }

    _isNavigatingToFinalScoreboard = true;

    _clipGeneration++;
    timer?.cancel();

    try {
      await _player.stop();
    } catch (_) {}

    await dbSub?.cancel();
    dbSub = null;



    if (!mounted) return;

    final gameActivated = fireData["gameActivated"];

    Navigator.of(context).pushNamedAndRemoveUntil(
      RoutesName.finalScorecard,
          (route) => false,
      arguments: {
        "game_id": gameActivated?["game_id"]?.toString() ?? widget.gameid,
        "host_id": gameActivated?["host_id"]?.toString() ?? widget.hostid,
      },
    );
  }

  Future<void> _handleGameEnded() async {
    _clipGeneration++;
    timer?.cancel();

    try {
      await _player.stop();
    } catch (_) {}

    await dbSub?.cancel();
    dbSub= null;

    if (!mounted) return;

    logout(context);
  }

  void _startTimerForClip({
    required int clipId,
    required int generation,
  }) {
    timer?.cancel();

    timer = Timer.periodic(
      const Duration(seconds: 1),
          (activeTimer) {
        /*
       * Prevent an old AutoRun clip timer from modifying current values
       * after a new clip has started.
       */
        if (!mounted ||
            generation != _clipGeneration ||
            _activeClipId != clipId) {
          activeTimer.cancel();
          return;
        }

        if (isPaused || current <= 0) {
          activeTimer.cancel();
          return;
        }

        setState(() {
          current = (current - 1).clamp(0, double.infinity);

          if (current <= 7) {
            sliderColor = AppColors.timerLast;
          } else if (current <= 14) {
            sliderColor = AppColors.timerMid;
          } else {
            sliderColor = AppColors.timerInitial;
          }
        });
      },
    );
  }
  Future<void> _playAudioForClip({
    required Clip clip,
    required int generation,
  }) async
  {
    if (gameDataModel.gameSound?.trim().toLowerCase() == "off") {
      return;
    }

    final fileName = clip.clipFileName?.trim();

    if (fileName == null || fileName.isEmpty) {
      debugPrint("No audio filename for clip=${clip.clipId}");
      return;
    }

    final url = "${AppUrl.clipBAseUrl}/$fileName";

    try {
      final mediaItem = MediaItem(
        id: "game_clip_${clip.clipId}",
        title: clip.songName?.isNotEmpty == true
            ? clip.songName!
            : "HFM Game Clip",
        artist: clip.ClipSinger ?? "",
        album: clip.ClipMovieName ?? "",
        duration: Duration(seconds: clip.timerLength ?? 0),
      );

      final source = AudioSource.uri(
        Uri.parse(url),
        tag: mediaItem,
      );

      await _player.setAudioSource(source);

      /*
     * If AutoRun moved to another clip while this URL was loading,
     * do not start this old clip audio.
     */
      if (!mounted ||
          generation != _clipGeneration ||
          _activeClipId != clip.clipId) {
        return;
      }

      await _player.play();

      debugPrint("Playing audio for clip=${clip.clipId}");
    } catch (error, stackTrace) {
      debugPrint("Error playing clip=${clip.clipId}: $error");
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  int? _getCumulativeScoreClipId(
      dynamic globalShowCumulativeScore,
      )
  {
    if (globalShowCumulativeScore is! Map) {
      return null;
    }

    final scoreData = globalShowCumulativeScore["data"];

    if (scoreData is! Map) {
      return null;
    }

    return int.tryParse(
      scoreData["current_clip_id"]?.toString() ?? "",
    );
  }
  Future<void> _startClipOnlyIfNeeded(int clipId) async {
    final isSameActiveClip = _activeClipId == clipId;

    /*
   * A same-clip event may be an intentional demo replay only if the
   * current mobile screen has already reached result/graph state.
   */
    final shouldTreatAsReplay = isSameActiveClip &&
        !_isLoadingClip &&
        (_resultShownForClipId == clipId || showResult || showScore);

    if (isSameActiveClip &&
        !_isLoadingClip &&
        !shouldTreatAsReplay) {
      debugPrint(
        "Ignoring duplicate Firebase update for playing clip=$clipId",
      );
      return;
    }

    if (shouldTreatAsReplay) {
      debugPrint(
        "Treating same clip as replay because result screen is currently open. "
            "clip=$clipId",
      );
    } else {
      debugPrint(
        "Starting a new clip. clip=$clipId, active=$_activeClipId",
      );
    }

    await _startClipSafely(clipId);
  }  Future<void> _startClipSafely(int clipId) async {
    _isLoadingClip = true;

    // Invalidates all previous timer/audio calls.
    final generation = ++_clipGeneration;

    timer?.cancel();

    try {
      await _player.stop();
    } catch (error) {
      debugPrint("Could not stop old clip audio: $error");
    }

    if (!mounted || generation != _clipGeneration) {
      return;
    }

    final clips = gameDataModel.clips;

    if (clips == null || clips.isEmpty) {
      debugPrint("Game clips are not loaded yet");
      _isLoadingClip = false;
      return;
    }

    final clip = clips.firstWhere(
          (item) => item.clipId == clipId,
      orElse: () => Clip(),
    );

    if (clip.clipId == null) {
      debugPrint("Clip not found in local game data. clipId=$clipId");
      _isLoadingClip = false;
      return;
    }

    final score = _getScoreForClipLevel(clip.clipLevel);

    if (!mounted || generation != _clipGeneration) {
      return;
    }

    setState(() {
      currentClip = clip;
      currentClipScore = score;

      _activeClipId = clipId;
      _resultShownForClipId = null;

      performAnswer = false;
      selectedOption = 0;
      isPaused = false;

      showResult = false;
      showScore = false;
      showRanking = false;

      answerPerform = "wrong";
      playerValues = [];

      current = (clip.timerLength ?? 0).toDouble();
      sliderColor = AppColors.timerInitial;

      currentClipScoreEarn = 0;
      totalUserScore = 0;
      currentRanking = 0;
      totalPlayers = 0;
      _answeredClipId = null;
      _resetFiftyFiftyForClip();
    });

    _isLoadingClip = false;

    if (_showHindi) {
      _translateCurrentOptions();
    }

    _startTimerForClip(
      clipId: clipId,
      generation: generation,
    );

    await _playAudioForClip(
      clip: clip,
      generation: generation,
    );
  }
  int _getScoreForClipLevel(String? level) {
    final score = gameDataModel.score;

    if (score == null) return 0;

    switch (level?.trim().toLowerCase()) {
      case "sa":
        return score.sa ?? 0;
      case "re":
        return score.re ?? 0;
      case "ga":
        return score.ga ?? 0;
      case "ma":
        return score.ma ?? 0;
      case "pa":
        return score.pa ?? 0;
      default:
        return 0;
    }
  }
  int? _getCurrentClipScoreId(dynamic currentClipScore) {
    if (currentClipScore is! Map) {
      return null;
    }

    final scoreData = currentClipScore["data"];

    if (scoreData is! Map) {
      return null;
    }

    return int.tryParse(
      scoreData["clip_id"]?.toString() ?? "",
    );
  }
  // fireDataManage() async {
  //   await localStorage.addData("game_status", "gameStart");
  //
  //   getGameData();
  //
  //   userModel = await SessionController().userModel;
  //   dbSub = dbref.onValue.listen((event) {
  //     final data = event.snapshot.value;
  //     fireData = data;
  //     debugPrint("🔥 REALTIME DATA: $data");
  //     if (fireData != null) {
  //       var clipscreen = fireData["globalClipScreenChange"];
  //       var globalShowCumulativeScore = fireData["globalShowCumulativeScore"];
  //       var globalClipScoreboard = fireData["globalClipScoreboard"];
  //       var globalFinalScoreboard = fireData["globalFinalScoreboard"];
  //       Map<String, dynamic> scoreMap = {};
  //       String globalClipScoreboardClipId = '';
  //
  //       if (globalClipScoreboard != null) {
  //         final dynamic data = fireData["globalClipScoreboard"]?["data"];
  //
  //         debugPrint("Score 11");
  //
  //         final rawData = globalClipScoreboard["data"];
  //
  //         if (rawData is Map) {
  //           debugPrint("Score 22");
  //           final firstEntry = data.values.first;
  //           if (firstEntry is Map) {
  //             globalClipScoreboardClipId = firstEntry["clip_id"].toString();
  //           }
  //
  //           scoreMap = Map<String, dynamic>.from(rawData);
  //         }
  //         else if (rawData is List) {
  //           debugPrint("Score 33");
  //
  //           for (int i = 0; i < rawData.length; i++) {
  //             final item = rawData[i];
  //             if (item != null && item is Map) {
  //               scoreMap[i.toString()] = item;
  //             }
  //           }
  //           debugPrint("Score ${scoreMap}");
  //           for (final item in data) {
  //             if (item is Map && item["clip_id"] != null) {
  //               globalClipScoreboardClipId = item["clip_id"].toString();
  //               break;
  //             }
  //           }
  //         }
  //       }
  //
  //
  //       if (clipscreen != null) {
  //         showRanking = false;
  //         showScore = false;
  //         // answerPerform = "wrong";
  //         if (globalFinalScoreboard != null &&
  //             globalFinalScoreboard['data'] != null) {
  //           dbSub.cancel();
  //           Navigator.of(context).pushNamedAndRemoveUntil(
  //             RoutesName.finalScorecard, (route) => false,
  //             arguments: {
  //               "game_id": fireData["gameActivated"]["game_id"].toString(),
  //               "host_id": fireData["gameActivated"]["host_id"].toString(),
  //             },);
  //         }
  //
  //         else if (scoreMap.isNotEmpty &&
  //             clipscreen["data"]["clip_id"].toString() == globalClipScoreboardClipId.toString()) {
  //           calculatePlayersAndRanking(
  //               scoreMap, clipscreen['data']['clip_id'].toString());
  //           debugPrint("ranking 00");
  //
  //           if (globalShowCumulativeScore != null) {
  //             debugPrint("ranking 11");
  //
  //
  //             if (clipscreen['data']['clip_id'].toString() == globalShowCumulativeScore['data']["current_clip_id"].toString()) {
  //               showRanking = true;
  //               setState(() {
  //
  //               });
  //             }
  //           }
  //         }
  //
  //         else if (fireData["currentClipScore"] != null &&
  //             clipscreen["data"]["clip_id"] ==
  //                 fireData["currentClipScore"]["data"]["clip_id"]) {
  //
  //           currentClip = gameDataModel.clips!.firstWhere(
  //                 (element) =>
  //             element.clipId.toString() ==
  //                 clipscreen["data"]["clip_id"].toString(),
  //             orElse: () => Clip(), // use your empty model
  //           );
  //
  //
  //           getOptionResultForGraph();
  //         }
  //         else {
  //           debugPrint("🔥 REALTIME DATA: $data");
  //
  //           performAnswer = false;
  //           selectedOption = 0;
  //           isPaused = false;
  //           showResult = false;
  //           showScore = false;
  //           answerPerform = "wrong";
  //           getCurrentClip(clipscreen["data"]["clip_id"]);
  //         }
  //
  //         // context.read<EventBloc>().add(GetClipInfoEvent(clip_id: clipscreen["data"]["clip_id"].toString()));
  //       }
  //       else {
  //         if (fireData['gameActivated'] == null) {
  //           _player.stop();
  //           dbSub.cancel();
  //           logout(context);
  //         }
  //       }
  //     }
  //   });
  // }
  Map<String, dynamic> _parseScoreboard(dynamic globalClipScoreboard) {
    if (globalClipScoreboard is! Map) {
      return {};
    }

    final rawScoreData = globalClipScoreboard["data"];

    if (rawScoreData is Map) {
      return Map<String, dynamic>.from(rawScoreData);
    }

    if (rawScoreData is List) {
      final result = <String, dynamic>{};

      for (var index = 0; index < rawScoreData.length; index++) {
        final item = rawScoreData[index];

        if (item is Map) {
          result[index.toString()] = Map<String, dynamic>.from(item);
        }
      }

      return result;
    }

    return {};
  }
  int? _getScoreboardClipId(Map<String, dynamic> scoreMap) {
    for (final value in scoreMap.values) {
      if (value is Map && value["clip_id"] != null) {
        return int.tryParse(value["clip_id"].toString());
      }
    }

    return null;
  }
  Future<void> _handlePlayTransition({
    required int clipId,
    int? transitionId,
  }) async {
    /*
   * Ignore duplicate snapshot for the same AutoRun transition.
   * If website does not send transition_id/version/updated_at,
   * duplicate protection still uses current state below.
   */
    if (transitionId != null &&
        transitionId == _lastHandledPlayTransitionId) {
      debugPrint("Ignoring duplicate play transition: $transitionId");
      return;
    }

    /*
   * If same clip is already playing and we are not showing a result,
   * ignore normal repeated Firebase snapshots.
   *
   * If website intends an actual replay of same clip, it must send a new
   * transition_id/version/updated_at. Then the code above permits it.
   */
    if (transitionId == null &&
        _activeClipId == clipId &&
        !_isShowingResultForCurrentClip &&
        !_isLoadingClip) {
      debugPrint("Ignoring duplicate clipPlay snapshot for clip=$clipId");
      return;
    }

    _lastHandledPlayTransitionId = transitionId;
    await _startClip(clipId);
  }

  Future<void> _startClip(int clipId) async {
    if (_isLoadingClip) {
      debugPrint("Clip load already in progress. New clip=$clipId");
    }

    _isLoadingClip = true;

    // Every new clip invalidates old timers and old async audio loads.
    final generation = ++_clipGeneration;

    timer?.cancel();

    try {
      await _player.stop();
    } catch (e) {
      debugPrint("Could not stop previous audio: $e");
    }

    if (!mounted || generation != _clipGeneration) return;

    final clips = gameDataModel.clips;
    if (clips == null || clips.isEmpty) {
      debugPrint("Cannot start clip: game clips are empty");
      _isLoadingClip = false;
      return;
    }

    final clip = clips.firstWhere(
          (item) => item.clipId == clipId,
      orElse: () => Clip(),
    );

    if (clip.clipId == null) {
      debugPrint("Clip not found in gameDataModel. clipId=$clipId");
      _isLoadingClip = false;
      return;
    }

    final clipScore = _scoreForLevel(clip.clipLevel);

    setState(() {
      currentClip = clip;
      currentClipScore = clipScore;

      _activeClipId = clipId;
      _answeredClipId = null;
      _isShowingResultForCurrentClip = false;

      selectedOption = 0;
      performAnswer = false;
      showResult = false;
      showScore = false;
      showRanking = false;

      answerPerform = "wrong";
      playerValues = [];

      currentClipScoreEarn = 0;
      totalUserScore = 0;
      currentRanking = 0;
      totalPlayers = 0;

      isPaused = false;
      current = (clip.timerLength ?? 0).toDouble();

      sliderColor = AppColors.timerInitial;
      _resetFiftyFiftyForClip();
    });

    _isLoadingClip = false;

    if (_showHindi) {
      _translateCurrentOptions();
    }

    _startTimer(
      clipId: clipId,
      generation: generation,
    );

    await _playClipAudio(
      clip: clip,
      generation: generation,
    );
  }

  int _scoreForLevel(String? level) {
    final score = gameDataModel.score;

    if (score == null) return 0;

    switch (level?.trim().toLowerCase()) {
      case "sa":
        return score.sa ?? 0;
      case "re":
        return score.re ?? 0;
      case "ga":
        return score.ga ?? 0;
      case "ma":
        return score.ma ?? 0;
      case "pa":
        return score.pa ?? 0;
      default:
        return 0;
    }
  }

  void calculatePlayersAndRanking(
      Map<String, dynamic> scoreMap,
      String currentClipID,
      )
  {
    final players = <Map<String, dynamic>>[];

    for (final rawPlayer in scoreMap.values) {
      if (rawPlayer is Map) {
        players.add(Map<String, dynamic>.from(rawPlayer));
      }
    }

    if (players.isEmpty) return;

    players.sort((a, b) {
      final scoreA = int.tryParse(a["totalScore"]?.toString() ?? "0") ?? 0;
      final scoreB = int.tryParse(b["totalScore"]?.toString() ?? "0") ?? 0;
      return scoreB.compareTo(scoreA);
    });

    final currentUserId = userModel.user?.id?.toString();

    final currentUserIndex = players.indexWhere(
          (player) => player["user_id"]?.toString() == currentUserId,
    );

    if (currentUserIndex == -1) {
      debugPrint("Current user not found in scoreboard");
      return;
    }

    final currentUser = players[currentUserIndex];
    final resultClipId = currentUser["clip_id"]?.toString();

    if (!mounted) return;

    setState(() {
      totalPlayers = players.length;
      currentRanking = currentUserIndex + 1;

      currentClipScoreEarn =
          int.tryParse(currentUser["clipScore"]?.toString() ?? "0") ?? 0;

      totalUserScore =
          int.tryParse(currentUser["totalScore"]?.toString() ?? "0") ?? 0;

      name = currentUser["full_name"]?.toString() ?? "";

      // Exact equality, not contains.
      showScore = resultClipId == currentClipID &&
          _activeClipId?.toString() == currentClipID;;
    });

    debugPrint(
      "Scoreboard => clip=$resultClipId, current=$currentClipID, "
          "rank=$currentRanking/$totalPlayers, "
          "clipScore=$currentClipScoreEarn, total=$totalUserScore",
    );
  }


  // getCurrentClip(int clipid) {
  //   currentClip = gameDataModel.clips!.firstWhere(
  //         (element) => element.clipId.toString() == clipid.toString(),
  //     orElse: () => Clip(), // use your empty model
  //   );
  //
  //   String level = currentClip.clipLevel ?? ""; // example: "Ga"
  //   Score score = gameDataModel.score!;
  //
  //
  //   switch (level) {
  //     case "Sa":
  //       currentClipScore = score.sa ?? 0;
  //       break;
  //     case "Re":
  //       currentClipScore = score.re ?? 0;
  //       break;
  //     case "Ga":
  //       currentClipScore = score.ga ?? 0;
  //       break;
  //     case "Ma":
  //       currentClipScore = score.ma ?? 0;
  //       break;
  //     case "Pa":
  //       currentClipScore = score.pa ?? 0;
  //       break;
  //   }
  //   totalScore += currentClipScore;
  //   current = currentClip.timerLength?.toDouble() ?? 0;
  //   // startTimer();
  //   setState(() {
  //
  //   });
  //   startTimer();
  //   playAudio("${AppUrl.clipBAseUrl}/${currentClip.clipFileName}");
  // }

  Future<void> getGameData() async {
    final map = await LocalStorage.readModel("get_game_data");

    if (map == null) {
      throw StateError(
        "Saved game data not found in local storage.",
      );
    }

    gameDataModel = GetGameDataModel.fromJson(map);

    debugPrint(
      "Game data loaded. Clips: ${gameDataModel.clips?.length ?? 0}",
    );
  }

  Future<void> _playClipAudio({
    required Clip clip,
    required int generation,
  }) async {
    if (gameDataModel.gameSound?.trim().toLowerCase() == "off") {
      return;
    }

    final fileName = clip.clipFileName?.trim();

    if (fileName == null || fileName.isEmpty) {
      debugPrint("Clip has no audio file. clipId=${clip.clipId}");
      return;
    }

    final url = "${AppUrl.clipBAseUrl}/$fileName";

    try {
      final mediaItem = MediaItem(
        id: "clip_${clip.clipId}",
        title: clip.songName?.isNotEmpty == true
            ? clip.songName!
            : "HFM Game Clip",
        artist: clip.ClipSinger ?? "",
        album: clip.ClipMovieName ?? "",
        duration: Duration(seconds: clip.timerLength ?? 0),
      );

      final source = AudioSource.uri(
        Uri.parse(url),
        tag: mediaItem,
      );

      await _player.setAudioSource(source);

      // A newer AutoRun transition started while audio was loading.
      if (!mounted ||
          generation != _clipGeneration ||
          _activeClipId != clip.clipId) {
        return;
      }

      await _player.play();

      debugPrint(
        "Started clip audio: clip=${clip.clipId}, generation=$generation, url=$url",
      );
    } catch (error, stackTrace) {
      debugPrint("Error while playing clip ${clip.clipId}: $error");
      debugPrintStack(stackTrace: stackTrace);
    }
  }
  // Future<void> playAudio(String url) async {
  //   debugPrint("Game Data Model :: ${gameDataModel.toJson()}");
  //   if (gameDataModel.gameSound?.toLowerCase().contains("off") ?? false) return;
  //   try {
  //     final mediaItem = MediaItem(
  //       id: currentClip.clipId?.toString() ?? '',
  //       title: currentClip.songName ?? 'Clip Audio',
  //       artist: currentClip.ClipSinger ?? '',
  //       album: currentClip.ClipMovieName ?? '',
  //       duration: Duration(seconds: currentClip.timerLength ?? 20),
  //       artUri: null,
  //     );
  //
  //     final source = AudioSource.uri(
  //       Uri.parse(url),
  //       tag: mediaItem,
  //     );
  //
  //     await _player.setAudioSource(source);
  //     await _player.play();
  //   } catch (e) {
  //     debugPrint("playAudio error: $e");
  //   }
  //   // try {
  //   //   await _player.setUrl(url);
  //   //   _player.play();
  //   // } catch (e) {
  //   //   debugPrint("Error while playing song ${e.toString()}");
  //   // }
  // }

  // void startTimer() {
  //   timer = Timer.periodic(const Duration(seconds: 1), (t) {
  //     if (!isPaused && current > 0) {
  //       setState(() {
  //         current--;
  //
  //         // Color changing logic
  //         if (current <= 7) {
  //           sliderColor = AppColors.timerLast;
  //         } else if (current <= 14) {
  //           sliderColor = AppColors.timerMid;
  //         } else {
  //           sliderColor = AppColors.timerInitial;
  //         }
  //       });
  //     } else {
  //       t.cancel();
  //     }
  //   });
  // }
  void _startTimer({
    required int clipId,
    required int generation,
  }) {
    timer?.cancel();

    timer = Timer.periodic(
      const Duration(seconds: 1),
          (activeTimer) {
        if (!mounted ||
            generation != _clipGeneration ||
            _activeClipId != clipId) {
          activeTimer.cancel();
          return;
        }

        if (isPaused || current <= 0) {
          activeTimer.cancel();
          return;
        }

        setState(() {
          current = (current - 1).clamp(0, double.infinity);

          if (current <= 7) {
            sliderColor = AppColors.timerLast;
          } else if (current <= 14) {
            sliderColor = AppColors.timerMid;
          } else {
            sliderColor = AppColors.timerInitial;
          }
        });
      },
    );
  }

  void pauseTimer() {
    timer?.cancel();

    if (!mounted) return;

    setState(() {
      isPaused = true;
    });

    // Do NOT call _player.pause() here.
  }
  @override
  void dispose() {
    _clipGeneration++;

    timer?.cancel();

    final subscription = dbSub;
    dbSub = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    unawaited(_player.dispose());

    super.dispose();
  }

  /// The user may (re)select an answer only while the clip timer is still
  /// running and neither the result nor the score screen is shown yet.
  bool get _canChangeAnswer =>
      currentClip.clipId != null && !showResult && !showScore && current > 0;

  /// The 50:50 lifeline can be used before answering, while the timer is
  /// running, as long as a use is still left and it hasn't been used for
  /// the current clip yet.
  bool get _canUseFiftyFifty =>
      _fiftyFiftyUsesLeft > 0 &&
      !_fiftyFiftyUsedForCurrentClip &&
      !performAnswer &&
      _canChangeAnswer;

  /// Resets the per-clip 50:50 state. Game-level uses are intentionally kept.
  void _resetFiftyFiftyForClip() {
    _fiftyFiftyUsedForCurrentClip = false;
    _fiftyFiftyAppliedForCurrentClip = false;
    _eliminatedOptionNumbers.clear();
  }

  /// Removes two wrong answers, keeping the correct answer and one random
  /// wrong answer. Halves the score earned for this clip.
  void _useFiftyFifty() {
    if (!_canUseFiftyFifty) return;

    final options = currentClip.options;
    if (options == null || options.length < 4) return;

    // Correct option matches the game's answer data (ClipCorrectOption "C").
    final correctIndex = options.indexWhere(
      (option) => (option.clipCorrectOption?.trim().toUpperCase() ?? "") == "C",
    );
    if (correctIndex == -1) return;

    final wrongIndices = <int>[
      for (int i = 0; i < options.length; i++)
        if (i != correctIndex) i,
    ];
    if (wrongIndices.length < 2) return;

    // Keep one random wrong answer; eliminate the remaining two.
    wrongIndices.shuffle(Random());
    final keptWrongIndex = wrongIndices.first;

    final eliminated = <int>{
      for (final index in wrongIndices)
        if (index != keptWrongIndex) index + 1,
    };

    setState(() {
      _eliminatedOptionNumbers
        ..clear()
        ..addAll(eliminated);
      _fiftyFiftyUsedForCurrentClip = true;
      _fiftyFiftyAppliedForCurrentClip = true;
      _fiftyFiftyUsesLeft--;
    });

    debugPrint(
      "50:50 used => eliminated=$eliminated, usesLeft=$_fiftyFiftyUsesLeft",
    );
  }

  /// Returns the text to display for the option at [index]: the Hindi
  /// (Devanagari) translation when Hindi is selected and available, otherwise
  /// the original English text.
  String _optionDisplayText(int index) {
    final english = currentClip.options?[index].clipOptionDesc ?? '';
    if (!_showHindi || english.trim().isEmpty) return english;
    return _hindiOptionCache[english.trim()] ?? english;
  }

  /// Toggles between English and Hindi for the 4 answer options only.
  void _onLanguageToggle(bool hindi) {
    if (_showHindi == hindi) return;
    setState(() {
      _showHindi = hindi;
    });
    if (hindi) {
      _translateCurrentOptions();
    }
  }

  /// Translates the current clip's option texts to Hindi (Devanagari script),
  /// caching results so repeated options are not translated twice.
  Future<void> _translateCurrentOptions() async {
    final options = currentClip.options;
    if (options == null || options.isEmpty) return;

    final pending = <String>[];
    for (final option in options) {
      final english = option.clipOptionDesc?.trim() ?? '';
      if (english.isEmpty) continue;
      if (!_hindiOptionCache.containsKey(english) && !pending.contains(english)) {
        pending.add(english);
      }
    }

    if (pending.isEmpty) return;

    if (mounted) {
      setState(() {
        _isTranslatingOptions = true;
      });
    }

    final translations = <String, String>{};
    for (final english in pending) {
      try {
        final result = await _translator.translate(english, from: 'en', to: 'hi');
        final translated = result.text.trim();
        if (translated.isNotEmpty) {
          translations[english] = translated;
        }
      } catch (e) {
        debugPrint('Hindi translation failed for "$english": $e');
      }
    }

    if (!mounted) return;

    setState(() {
      _hindiOptionCache.addAll(translations);
      _isTranslatingOptions = false;
    });
  }

  /// Builds a single segment of the English/Hindi toggle.
  Widget _languageChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.op1Color : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.op1Color,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  void submitAnswer({
    required Option option,
    required int optionNumber,
  })
  {
    final clipAtAnswerTime = currentClip;
    final clipId = clipAtAnswerTime.clipId;

    if (clipId == null || showResult || showScore) {
      return;
    }

    // Answers can only be changed/selected until the 20s timer runs out.
    if (current <= 0) {
      return;
    }

    // Ignore re-taps on the option that is already selected.
    if (performAnswer && selectedOption == optionNumber) {
      return;
    }

    final answerCode =
        option.clipCorrectOption?.trim().toUpperCase() ?? "";

    final isCorrect = answerCode == "C";

    final clipTimer = clipAtAnswerTime.timerLength ?? 0;
    final remainingSeconds = current.clamp(0, clipTimer.toDouble()).toInt();
    final responseTime = (clipTimer - remainingSeconds).clamp(0, clipTimer);

    final rawScore = clipTimer > 0
        ? (1 - responseTime / clipTimer / 2) * currentClipScore
        : 0.0;

    final baseScore = isCorrect ? rawScore.toInt() : 0;

    // Using the 50:50 lifeline for this clip halves the score earned.
    final earnedScore =
        _fiftyFiftyAppliedForCurrentClip ? (baseScore ~/ 2) : baseScore;

    setState(() {
      selectedOption = optionNumber;
      performAnswer = true;

      // Keep answer state tied to this clip.
      _answeredClipId = clipId;

      // This is immediate UI state only.
      answerPerform = isCorrect ? "right" : "wrong";
    });

    debugPrint(
      "Submitting answer => "
          "clipId=$clipId, "
          "optionId=${option.id}, "
          "answerCode=$answerCode, "
          "isCorrect=$isCorrect, "
          "responseTime=$responseTime, "
          "score=$earnedScore",
    );

    context.read<EventBloc>().add(
      SubmitClipAnswerEvent(
        host_id: widget.hostid,
        game_id: widget.gameid,
        clip_id: clipId.toString(),
        is_demo_clip: clipAtAnswerTime.isDemoClip?.toString() ?? "",
        response_time: responseTime.toString(),
        user_id: userModel.user?.id?.toString() ?? "",
        answer_id: option.id?.toString() ?? "",
        score: earnedScore.toString(),
      ),
    );

    // Intentionally do not pause timer/audio here:
    // requirement says song must continue after answer selection.
  }

  Future<void> _showResultForClip(int clipId) async {

    if (_activeClipId != clipId) {
      debugPrint(
        "Ignoring old result for clip=$clipId; active=$_activeClipId",
      );
      return;
    }

    /*
   * Firebase onValue can fire repeatedly for same result.
   */
    if (_resultShownForClipId == clipId) {
      debugPrint("Result already shown for clip=$clipId");
      return;
    }

    final currentClipScoreData = fireData["currentClipScore"];

    if (currentClipScoreData is! Map) {
      return;
    }

    final rawScoreData = currentClipScoreData["data"];

    if (rawScoreData is! Map) {
      return;
    }

    final scoreClipId = int.tryParse(
      rawScoreData["clip_id"]?.toString() ?? "",
    );

    if (scoreClipId != clipId) {
      debugPrint(
        "Score is for clip=$scoreClipId, active result clip=$clipId",
      );
      return;
    }

    final options = currentClip.options ?? const <Option>[];
    final values = <int>[];

    for (final option in options) {
      final optionId = option.id?.toString();
      final rawValue = optionId == null ? 0 : rawScoreData[optionId];

      final value = rawValue is int
          ? rawValue
          : int.tryParse(rawValue?.toString() ?? "0") ?? 0;

      values.add(value);
    }

    if (!mounted || _activeClipId != clipId) {
      return;
    }

    if (_player.playing) {
      await _player.pause();

      debugPrint(
        "Paused audio because graph/result is visible for clip=$clipId",
      );
    }

    setState(() {
      playerValues = values;
      showResult = true;
      showScore = false;
      _resultShownForClipId = clipId;
    });


    debugPrint(
      "Showing option result for clip=$clipId => $values",
    );
  }
  // void getOptionResultForGraph() {
  //   if (fireData == null) return;
  //
  //   final scoreData = fireData["currentClipScore"]?["data"];
  //   if (scoreData is! Map) return;
  //
  //   final Map<String, dynamic> scoreMap =
  //   Map<String, dynamic>.from(scoreData);
  //
  //   /// options list from your currentClip JSON
  //   final List<Option> options = currentClip.options ?? [];
  //
  //   /// clear previous values
  //   playerValues = [];
  //
  //   for (var option in options) {
  //     final optionId = option.id.toString(); // 36165, 36161...
  //
  //     /// match firebase key with option.id
  //     final value = scoreMap[optionId] ?? 0;
  //
  //     playerValues.add(value);
  //   }
  //
  //   showResult = true;
  //   showScore = false;
  //   // answerPerform = "wrong";
  //   _player.pause();
  //
  //   if (mounted) {
  //     setState(() {});
  //   }
  //
  //   debugPrint("Ordered Player Values: $playerValues");
  // }
  @override
  Widget build(BuildContext context) {
    if (_isInitializing) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_initializationError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                "Unable to load the game.",
                style: TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _initializeGame,
                child: const Text("Retry"),
              ),
            ],
          ),
        ),
      );
    }
    return
      showScore
          ? showScoreScreen()
          : Scaffold(
        appBar: AppBar(
          centerTitle: true,
          elevation: 6,
          shadowColor: Colors.black.withOpacity(0.6),
          backgroundColor: Colors.white,
          title: Text("HFMGame", style: TextStyle(
              fontWeight: FontWeight.w500
          ),),
          actions: [
            Container(
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: AppColors.lightestGrey
              ),
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              margin: EdgeInsets.only(right: 10),
              child: Text(
                "${currentClip.clipOrderNo ?? 0}/${(gameDataModel.clips
                    ?.length ?? 0) - 1}",
                style: TextStyle(
                    color: Colors.black
                ),),
            )
          ],
          leading: IconButton(onPressed: () {
            logout(context);
          },
              icon: Icon(Icons.logout)),
        ),
        body: BlocListener<EventBloc, EventState>(
          listener: (context, state) {

          },
          child: SafeArea(
            child: Container(
            padding: EdgeInsets.symmetric(vertical: 15),
            child:

            Column(
              children: [
                Row(
                  children: [
                    Container(
                      height: 30,
                      width: 150,
                      padding: const EdgeInsets.only(left: 10.0, right: 10),
                      decoration: BoxDecoration(
                          image: DecorationImage(image: AssetImage(
                              currentClip.clipLevel?.toLowerCase().contains(
                                  "sa") ?? false
                                  ? AppImages.saRectLeft
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("re") ?? false
                                  ? AppImages.reRectLeft
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ga") ?? false
                                  ? AppImages.gaRectLeft
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ma") ?? false
                                  ? AppImages.maRectLeft
                                  : AppImages.paRectLeft

                          ),
                            fit: BoxFit.fill, // fills the container
                          )
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text("Level - ",
                            style: TextStyle(
                                color: AppColors.saTextColor,
                                fontSize: 18
                            ),),
                          Image.asset(AppImages.sa,
                              height: 20),
                          const SizedBox(width: 5),
                          Text("${currentClip.clipLevel ?? ""}",
                            style: TextStyle(
                                color: AppColors.saTextColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 18

                            ),)
                        ],
                      ),
                    ),
                    Spacer(),
                    Container(
                      height: 30,
                      width: 120,
                      padding: const EdgeInsets.only(left: 10.0, right: 10),
                      decoration: BoxDecoration(
                          image: DecorationImage(image: AssetImage(
                              currentClip.clipLevel?.toLowerCase().contains(
                                  "sa") ?? false
                                  ? AppImages.saRectRight
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("re") ?? false
                                  ? AppImages.reRectRight
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ga") ?? false
                                  ? AppImages.gaRectRight
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ma") ?? false
                                  ? AppImages.maRectRight
                                  : AppImages.paRectRight
                          ),
                            fit: BoxFit.fill, // fills the container
                          )
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Image.asset(
                              currentClip.clipLevel?.toLowerCase().contains(
                                  "sa") ?? false
                                  ? AppImages.saStar
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("re") ?? false
                                  ? AppImages.reStar
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ga") ?? false
                                  ? AppImages.gaStar
                                  : currentClip.clipLevel
                                  ?.toLowerCase()
                                  .contains("ma") ?? false
                                  ? AppImages.maStar
                                  : AppImages.paStar
                          ),
                          const SizedBox(width: 10,),
                          Text("${currentClipScore}",
                            style: TextStyle(
                                color: AppColors.saTextColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 18

                            ),)
                        ],
                      ),
                    ),

                  ],
                ),
                const SizedBox(height: 30,),
                Text(
                  "Do you recognize the song? \n Click on your answer below.",
                  style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w500,
                      fontSize: 18
                  ),
                  textAlign: TextAlign.center,),
                const SizedBox(height: 10,),
                if (!showResult)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.op1Color, width: 1.5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _languageChip(
                              label: "English",
                              selected: !_showHindi,
                              onTap: () => _onLanguageToggle(false),
                            ),
                            _languageChip(
                              label: "हिंदी",
                              selected: _showHindi,
                              onTap: () => _onLanguageToggle(true),
                            ),
                          ],
                        ),
                      ),
                      if (_isTranslatingOptions) ...[
                        const SizedBox(width: 10),
                        const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                const SizedBox(height: 10,),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IgnorePointer(
                            ignoring: !_canChangeAnswer ||
                                _eliminatedOptionNumbers.contains(1),
                            child: AnimatedOpacity(
                              duration: Duration(milliseconds: 300),
                              opacity: _eliminatedOptionNumbers.contains(1)
                                  ? 0.15
                                  : performAnswer
                                  ? (selectedOption == 1 || (showResult &&
                                  (currentClip.options?[0].clipCorrectOption
                                      .toString().contains("C") ?? false))
                                  ? 1.0 : 0.4) // fade others
                                  : 1.0,
                              child: InkWell(
                                onTap: () {
                                  final option = currentClip.options?[0];
                                  if (option == null) return;

                                  submitAnswer(
                                    option: option,
                                    optionNumber: 1,
                                  );
                                },                                child: Stack(
                                  alignment: AlignmentDirectional.topEnd,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Container(
                                        height: MediaQuery
                                            .of(context)
                                            .size
                                            .height * .2,
                                        width: MediaQuery
                                            .of(context)
                                            .size
                                            .width * .4,
                                        decoration: BoxDecoration(
                                            color: AppColors.op1Color,
                                            borderRadius: BorderRadius.circular(
                                                15),
                                            border: Border.all(
                                                width: performAnswer &&
                                                    (((currentClip.options?[0]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                        &&
                                                        selectedOption == 1) ||
                                                        ((currentClip
                                                            .options?[0]
                                                            .clipCorrectOption
                                                            .toString()
                                                            .contains("C") ??
                                                            false)))
                                                    ? 4 : 0,
                                                color: showResult &&
                                                    (currentClip.options?[0]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("C") ?? false)
                                                    ? AppColors.rightAnswerColor
                                                    : showResult &&
                                                    performAnswer &&
                                                    selectedOption == 1 &&
                                                    (currentClip.options?[0]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                    ? AppColors.wrongAnswerColor
                                                    : !showResult &&
                                                    performAnswer
                                                    ? AppColors.grey
                                                    : Colors.white
                                            )
                                        ),
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 10),
                                        child: Column(
                                          children: [
                                            Align(
                                                alignment: Alignment.topLeft,
                                                child: Image.asset(
                                                  AppImages.Option1Icon,
                                                  height: 20,
                                                  width: 20,)),
                                            const SizedBox(height: 15,),
                                            Expanded(
                                              child: Center(
                                                child: AutoSizeText(
                                                  _optionDisplayText(0),
                                                  textAlign: TextAlign.center,
                                                  minFontSize: 10,
                                                  maxFontSize: 18,
                                                  maxLines: 5,
                                                  overflow: TextOverflow.visible,
                                                  wrapWords: true,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 18,
                                                    height: 1.15,
                                                  ),
                                                ),
                                              ),
                                            )
                                          ],
                                        ),
                                      ),
                                    ),

                                    showResult && performAnswer &&
                                        selectedOption == 1 &&
                                        (currentClip.options?[0]
                                            .clipCorrectOption
                                            .toString()
                                            .contains("W") ?? false) ?
                                    Image.asset(AppImages.wrong,
                                      width: 30,
                                      height: 30,) : Container(),

                                    showResult && (currentClip.options?[0]
                                        .clipCorrectOption
                                        .toString()
                                        .contains("C") ?? false) ?
                                    Image.asset(AppImages.right,
                                      width: 30,
                                      height: 30,) : Container()
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10,),
                          IgnorePointer(
                            ignoring: !_canChangeAnswer ||
                                _eliminatedOptionNumbers.contains(2),
                            child: AnimatedOpacity(
                              duration: Duration(milliseconds: 300),
                              opacity: _eliminatedOptionNumbers.contains(2)
                                  ? 0.15
                                  : performAnswer
                                  ? (selectedOption == 2 || (showResult &&
                                  (currentClip.options?[1].clipCorrectOption
                                      .toString().contains("C") ?? false))
                                  ? 1.0 : 0.4) // fade others
                                  : 1.0,
                              child: InkWell(
                                onTap: () {
                                  final option = currentClip.options?[1];
                                  if (option == null) return;

                                  submitAnswer(
                                    option: option,
                                    optionNumber: 2,
                                  );
                                },                                child: Stack(
                                  alignment: AlignmentDirectional.topEnd,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Container(
                                        height: MediaQuery
                                            .of(context)
                                            .size
                                            .height * .2,
                                        width: MediaQuery
                                            .of(context)
                                            .size
                                            .width * .4,
                                        decoration: BoxDecoration(
                                            color: AppColors.op2Color,
                                            borderRadius: BorderRadius.circular(
                                                15),
                                            border: Border.all(
                                                width: performAnswer &&
                                                    (((currentClip.options?[1]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                        &&
                                                        selectedOption == 2) ||
                                                        ((currentClip
                                                            .options?[1]
                                                            .clipCorrectOption
                                                            .toString()
                                                            .contains("C") ??
                                                            false)))
                                                    ? 4 : 0,
                                                color: showResult &&
                                                    (currentClip.options?[1]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("C") ?? false)
                                                    ? AppColors.rightAnswerColor
                                                    : showResult &&
                                                    performAnswer &&
                                                    selectedOption == 2 &&
                                                    (currentClip.options?[1]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                    ? AppColors.wrongAnswerColor
                                                    : !showResult &&
                                                    performAnswer
                                                    ? AppColors.grey
                                                    : Colors.white
                                            )

                                        ),
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 10),
                                        child: Column(
                                          children: [
                                            Align(
                                                alignment: Alignment.topLeft,
                                                child: Image.asset(
                                                  AppImages.Option2Icon,
                                                  height: 20,
                                                  width: 20,)),
                                            const SizedBox(height: 15,),

                                            Expanded(
                                              child: Center(
                                                child: AutoSizeText(
                                                  _optionDisplayText(1),
                                                  textAlign: TextAlign.center,
                                                  minFontSize: 10,
                                                  maxFontSize: 18,
                                                  maxLines: 5,
                                                  overflow: TextOverflow.visible,
                                                  wrapWords: true,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 18,
                                                    height: 1.15,
                                                  ),
                                                ),
                                              ),
                                            )
                                          ],
                                        ),
                                      ),
                                    ),
                                    showResult && performAnswer &&
                                        selectedOption == 2 &&
                                        (currentClip.options?[1]
                                            .clipCorrectOption
                                            .toString()
                                            .contains("W") ?? false) ?
                                    Image.asset(AppImages.wrong,
                                      width: 30,
                                      height: 30,) : Container(),

                                    showResult && (currentClip.options?[1]
                                        .clipCorrectOption
                                        .toString()
                                        .contains("C") ?? false) ?
                                    Image.asset(AppImages.right,
                                      width: 30,
                                      height: 30,) : Container()
                                  ],
                                ),
                              ),
                            ),
                          ),


                        ],
                      ),
                      const SizedBox(height: 20,),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IgnorePointer(
                            ignoring: !_canChangeAnswer ||
                                _eliminatedOptionNumbers.contains(3),
                            child: AnimatedOpacity(
                              duration: Duration(milliseconds: 300),
                              opacity: _eliminatedOptionNumbers.contains(3)
                                  ? 0.15
                                  : performAnswer
                                  ? (selectedOption == 3 || (showResult &&
                                  (currentClip.options?[2].clipCorrectOption
                                      .toString().contains("C") ?? false))
                                  ? 1.0 : 0.4) // fade others
                                  : 1.0,
                              child: InkWell(
                                onTap: () {
                                  final option = currentClip.options?[2];
                                  if (option == null) return;

                                  submitAnswer(
                                    option: option,
                                    optionNumber: 3,
                                  );
                                },
                                child: Stack(

                                alignment: AlignmentDirectional.topEnd,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Container(
                                        height: MediaQuery
                                            .of(context)
                                            .size
                                            .height * .2,
                                        width: MediaQuery
                                            .of(context)
                                            .size
                                            .width * .4,
                                        decoration: BoxDecoration(
                                            color: AppColors.op3Color,
                                            borderRadius: BorderRadius.circular(
                                                15),
                                            border: Border.all(
                                                width: performAnswer &&
                                                    (((currentClip.options?[2]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                        &&
                                                        selectedOption == 3) ||
                                                        ((currentClip
                                                            .options?[2]
                                                            .clipCorrectOption
                                                            .toString()
                                                            .contains("C") ??
                                                            false)))
                                                    ? 4 : 0,
                                                color: showResult &&
                                                    (currentClip.options?[2]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("C") ?? false)
                                                    ? AppColors.rightAnswerColor
                                                    : showResult &&
                                                    performAnswer &&
                                                    selectedOption == 3 &&
                                                    (currentClip.options?[2]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                    ? AppColors.wrongAnswerColor
                                                    : !showResult &&
                                                    performAnswer
                                                    ? AppColors.grey
                                                    : Colors.white
                                            )

                                        ),
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 10),
                                        child: Column(
                                          children: [
                                            Align(
                                                alignment: Alignment.topLeft,
                                                child: Image.asset(
                                                  AppImages.Option3Icon,
                                                  height: 20,
                                                  width: 20,)),
                                            const SizedBox(height: 15,),
                                            Expanded(
                                              child: Center(
                                                child: AutoSizeText(
                                                  _optionDisplayText(2),
                                                  textAlign: TextAlign.center,
                                                  minFontSize: 10,
                                                  maxFontSize: 18,
                                                  maxLines: 5,
                                                  overflow: TextOverflow.visible,
                                                  wrapWords: true,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 18,
                                                    height: 1.15,
                                                  ),
                                                ),
                                              ),
                                            )                                          ],
                                        ),
                                      ),
                                    ),
                                    showResult && performAnswer &&
                                        selectedOption == 3 &&
                                        (currentClip.options?[2]
                                            .clipCorrectOption
                                            .toString()
                                            .contains("W") ?? false) ?
                                    Image.asset(AppImages.wrong,
                                      width: 30,
                                      height: 30,) : Container(),

                                    showResult && (currentClip.options?[2]
                                        .clipCorrectOption
                                        .toString()
                                        .contains("C") ?? false) ?
                                    Image.asset(AppImages.right,
                                      width: 30,
                                      height: 30,) : Container()
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10,),
                          IgnorePointer(
                            ignoring: !_canChangeAnswer ||
                                _eliminatedOptionNumbers.contains(4),
                            child: AnimatedOpacity(
                              duration: Duration(milliseconds: 300),
                              opacity: _eliminatedOptionNumbers.contains(4)
                                  ? 0.15
                                  : performAnswer
                                  ? (selectedOption == 4 || (showResult &&
                                  (currentClip.options?[3].clipCorrectOption
                                      .toString().contains("C") ?? false))
                                  ? 1.0 : 0.4) // fade others
                                  : 1.0,
                              child: InkWell(
                                onTap: () {
                                  final option = currentClip.options?[3];
                                  if (option == null) return;

                                  submitAnswer(
                                    option: option,
                                    optionNumber: 4,
                                  );
                                },
                                child: Stack(
                                  alignment: AlignmentDirectional.topEnd,

                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Container(
                                        height: MediaQuery
                                            .of(context)
                                            .size
                                            .height * .2,
                                        width: MediaQuery
                                            .of(context)
                                            .size
                                            .width * .4,
                                        decoration: BoxDecoration(
                                            color: AppColors.op4Color,
                                            borderRadius: BorderRadius.circular(
                                                15),
                                            border: Border.all(
                                                width: performAnswer &&
                                                    (((currentClip.options?[3]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                        &&
                                                        selectedOption == 4) ||
                                                        ((currentClip
                                                            .options?[3]
                                                            .clipCorrectOption
                                                            .toString()
                                                            .contains("C") ??
                                                            false)))
                                                    ? 4 : 0,
                                                color: showResult &&
                                                    (currentClip.options?[3]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("C") ?? false)
                                                    ? AppColors.rightAnswerColor
                                                    : showResult &&
                                                    performAnswer &&
                                                    selectedOption == 4 &&
                                                    (currentClip.options?[3]
                                                        .clipCorrectOption
                                                        .toString()
                                                        .contains("W") ?? false)
                                                    ? AppColors.wrongAnswerColor
                                                    : !showResult &&
                                                    performAnswer
                                                    ? AppColors.grey
                                                    : Colors.white
                                            )

                                        ),
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 10),
                                        child: Column(
                                          children: [
                                            Align(
                                                alignment: Alignment.topLeft,
                                                child: Image.asset(
                                                  AppImages.Option4Icon,
                                                  height: 20,
                                                  width: 20,)),
                                            const SizedBox(height: 15,),

                                            Expanded(
                                              child: Center(
                                                child: AutoSizeText(
                                                  _optionDisplayText(3),
                                                  textAlign: TextAlign.center,
                                                  minFontSize: 10,
                                                  maxFontSize: 18,
                                                  maxLines: 5,
                                                  overflow: TextOverflow.visible,
                                                  wrapWords: true,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 18,
                                                    height: 1.15,
                                                  ),
                                                ),
                                              ),
                                            )                                          ],
                                        ),
                                      ),
                                    ),
                                    showResult && performAnswer &&
                                        selectedOption == 4 &&
                                        (currentClip.options?[3]
                                            .clipCorrectOption
                                            .toString()
                                            .contains("W") ?? false) ?
                                    Image.asset(AppImages.wrong,
                                      width: 30,
                                      height: 30,) : Container(),

                                    showResult && (currentClip.options?[3]
                                        .clipCorrectOption
                                        .toString()
                                        .contains("C") ?? false) ?
                                    Image.asset(AppImages.right,
                                      width: 30,
                                      height: 30,) : Container()
                                  ],
                                ),
                              ),
                            ),
                          ),


                        ],
                      ),

                    ],
                  ),
                ),

                if (!showResult) ...[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(25),
                          onTap: _canUseFiftyFifty ? _useFiftyFifty : null,
                          child: Opacity(
                            opacity: _canUseFiftyFifty ? 1.0 : 0.5,
                            child: Container(
                              height: 46,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              decoration: BoxDecoration(
                                color: AppColors.op1Color,
                                borderRadius: BorderRadius.circular(25),
                                border: Border.all(
                                  color: AppColors.darkPrimaryColor,
                                  width: 2,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.filter_2,
                                    color: AppColors.darkPrimaryColor,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    "50:50",
                                    style: GoogleFonts.roboto(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    "x$_fiftyFiftyUsesLeft",
                                    style: GoogleFonts.roboto(
                                      color: AppColors.darkPrimaryColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10.0),
                      child:
                      showResult
                          ? FourBarGraph(playerValues: playerValues,)
                          :
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          disabledActiveTrackColor: sliderColor,
                          disabledInactiveTrackColor: Colors.grey.shade300,
                          disabledThumbColor: sliderColor,
                          thumbColor: sliderColor,

                          overlayColor: sliderColor.withOpacity(0.3),
                          trackHeight: 10,
                          // Bigger slider


                          // Bigger thumb + text inside
                          thumbShape: TextThumbShape(
                            thumbRadius: 18, // Bigger thumb
                            text: current.toInt().toString(),
                          ),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                            min: 0,
                            max: 20,
                            value: current,

                            onChanged: null
                        ),
                      ),
                    ),
                  ),
                ),


              ],

            ),
          ),
          ),
        ),
      );
  }

/*
  showScoreScreen(){
    return Scaffold(
      body: Container(
        height: MediaQuery.of(context).size.height,
        width: MediaQuery.of(context).size.width,
        decoration: BoxDecoration(
          color: answerPerform == "wrong"
              ? AppColors.scoreWrongColor
              : null,
          image:
          answerPerform == 'wrong'
              ? null // ❌ hide image
              : DecorationImage(
              image: AssetImage(AppImages.scorecardBg,),
              fit: BoxFit.fill
          ),
        ),
        padding: EdgeInsets.all(10),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            answerPerform == 'wrong'
            ?Container()
           :
            Image.asset(AppImages.star),
            const SizedBox(height: 20),
            Text(
              "${answerPerform == 'right' ? "Awesome" : "Sorry!"}, ${name.toUpperCase()}",
              style: GoogleFonts.roboto(
                fontSize: 35,
                color: Colors.white,
                fontWeight: FontWeight.w500,
                height: 1.0,
              ),
            ),
            Text(
              "${answerPerform == 'wrong' ? "That is not the right answer!" : "You got the right answer!"}",
              style: GoogleFonts.roboto(
                fontSize: 30,
                color: Colors.white,
                fontWeight: FontWeight.w300,
                height: 1.0,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 50),

            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                children: [
                  TextSpan(
                    text: "You added ",
                    style: GoogleFonts.roboto(
                      fontSize: 25,
                      fontWeight: FontWeight.w400,
                      height: 1.0,
                      color: Colors.white,

                    ),
                  ),
                  TextSpan(
                    text: "+${currentClipScoreEarn} ",
                    style: GoogleFonts.roboto(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                      color: AppColors.darkPrimaryColor,

                    ),
                  ),
                  TextSpan(
                    text: "and your \n Total score is now ",
                    style: GoogleFonts.roboto(
                      fontSize: 25,
                      fontWeight: FontWeight.w400,
                      height: 1.0,
                      color: Colors.white,

                    ),
                  ),
                  TextSpan(
                    text: "${totalUserScore} ",
                    style: GoogleFonts.roboto(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                      color: AppColors.darkPrimaryColor,

                    ),
                  ),


                ],
              ),
            ),

            const SizedBox(height: 50),
            Visibility(
              visible: showRanking,
              child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: "And you are now number \n ",
                      style: GoogleFonts.roboto(
                        fontSize: 25,
                        fontWeight: FontWeight.w400,
                        height: 1.0,
                        color: Colors.white,

                      ),
                    ),
                    TextSpan(
                      text: "${currentRanking}",
                      style: GoogleFonts.roboto(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                        color:  AppColors.darkPrimaryColor,

                      ),
                    ),
                    TextSpan(
                      text: " out of ",
                      style: GoogleFonts.roboto(
                        fontSize: 25,
                        fontWeight: FontWeight.w400,
                        height: 1.0,
                        color: Colors.white,

                      ),
                    ),
                    TextSpan(
                      text: "${totalPlayers} ",
                      style: GoogleFonts.roboto(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                        color: AppColors.darkPrimaryColor,

                      ),
                    ),

                    TextSpan(
                      text: "players",
                      style: GoogleFonts.roboto(
                        fontSize: 25,
                        fontWeight: FontWeight.w400,
                        height: 1.0,
                        color: Colors.white,

                      ),
                    ),


                  ],
                ),
              ),
            ),
            const SizedBox(height: 30),

            Container(
              padding: EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.secondaryColor, width: 2),
                borderRadius: BorderRadius.circular(10),
                color: AppColors.white,
              ),
              margin: EdgeInsets.all(5),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text("Song Name:",
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.left,
                        softWrap: true,),
                      Expanded(
                        child: Text("${correctAnswerOb?.clipOptionDesc ?? ""}",
                          style: TextStyle(
                            color: AppColors.primaryColor,
                            fontSize: 14,
                            fontWeight: FontWeight.bold
                          ),
                          textAlign: TextAlign.center,
                          softWrap: true,),
                      ),

                    ],
                  ),
                  Row(
                    children: [
                      Text("Year:",
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.start,
                        softWrap: true,),
                      Expanded(
                        child: Text("1971",
                          style: TextStyle(
                              color: AppColors.primaryColor,
                              fontSize: 14,
                              fontWeight: FontWeight.bold
                          ),
                          textAlign: TextAlign.center,
                          softWrap: true,),
                      ),

                    ],
                  ),
                  Row(
                    children: [
                      Text("Singer",
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,),
                      Expanded(
                        child: Text("Asha Bhosle",
                          style: TextStyle(
                              color: AppColors.primaryColor,
                              fontSize: 14,
                              fontWeight: FontWeight.bold
                          ),
                          textAlign: TextAlign.center,
                          softWrap: true,),
                      ),

                    ],
                  ),
                  Row(
                    children: [
                      Text("Composer:",
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,),
                      Expanded(
                        child: Text("O. P. Narayan",
                          style: TextStyle(
                              color: AppColors.primaryColor,
                              fontSize: 14,
                              fontWeight: FontWeight.bold
                          ),
                          textAlign: TextAlign.center,
                          softWrap: true,),
                      ),

                    ],
                  ),
                  Row(
                    children: [
                      Text("Lyricist",
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,),
                      Expanded(
                        child: Text("S.H. Bihari",
                          style: TextStyle(
                              color: AppColors.primaryColor,
                              fontSize: 14,
                              fontWeight: FontWeight.bold
                          ),
                          textAlign: TextAlign.center,
                          softWrap: true,),
                      ),

                    ],
                  ),

                ],
              ),
            )




          ],
        ),
      ),
    );
  }
*/


  Widget showScoreScreen() {
    final size = MediaQuery
        .of(context)
        .size;
    final bool isWrong = answerPerform == 'wrong';

    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ---------- TOP RESULT BANNER ----------
              Container(
                width: size.width,
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 40),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isWrong
                        ? [
                      AppColors.scoreWrongColor,
                      AppColors.scoreWrongColor.withOpacity(0.85),
                    ]
                        : [
                      AppColors.primaryColor,
                      AppColors.primaryColor.withOpacity(0.85),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Result icon: cross for wrong, star for right
                    Container(
                      width: 90,
                      height: 90,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.25),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        alignment: Alignment.center,
                        child: isWrong
                            ? Icon(
                            Icons.close, color: AppColors.scoreWrongColor,
                            size: 40)
                            : Image.asset(
                            AppImages.star, width: 40, height: 40),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      "${isWrong ? "Oops!" : "Awesome"}\n${name.toUpperCase()}",
                      textAlign: TextAlign.center,
                      style: GoogleFonts.roboto(
                        fontSize: 32,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isWrong
                          ? "That is not the right answer!"
                          : "You got the right answer!",
                      textAlign: TextAlign.center,
                      style: GoogleFonts.roboto(
                        fontSize: 17,
                        color: Colors.white,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),

              Transform.translate(
                offset: const Offset(0, -30),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ---------- SCORE CARD (two columns) ----------
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.08),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: IntrinsicHeight(
                          child: Row(
                            children: [
                              Expanded(
                                child: _ScoreColumn(
                                  icon: Icons.add_circle,
                                  iconColor: AppColors.darkPrimaryColor,
                                  iconBackground: AppColors.darkPrimaryColor
                                      .withOpacity(0.12),
                                  label: "You added",
                                  value: "+${currentClipScoreEarn}",
                                  caption: "to your score",
                                ),
                              ),
                              const VerticalDivider(width: 1, thickness: 1),
                              Expanded(
                                child: _ScoreColumn(
                                  icon: Icons.star,
                                  iconColor: AppColors.scoreWrongColor,
                                  iconBackground: AppColors.scoreWrongColor
                                      .withOpacity(0.12),
                                  label: "Total score",
                                  value: "${totalUserScore}",
                                  caption: "points",
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // ---------- RANK CARD ----------
                      Visibility(
                        visible: showRanking,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 16),
                            decoration: BoxDecoration(
                              color: AppColors.scoreWrongColor.withOpacity(
                                  0.06),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.scoreWrongColor
                                        .withOpacity(0.12),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(Icons.emoji_events,
                                      color: AppColors.scoreWrongColor,
                                      size: 28),
                                ),
                                const SizedBox(width: 16),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "Current Rank",
                                      style: GoogleFonts.roboto(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primaryColor,
                                      ),
                                    ),
                                    Text(
                                      "${currentRanking}",
                                      style: GoogleFonts.roboto(
                                        fontSize: 30,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.scoreWrongColor,
                                        height: 1.1,
                                      ),
                                    ),
                                    Text(
                                      "out of ${totalPlayers} players",
                                      style: GoogleFonts.roboto(
                                        fontSize: 14,
                                        color: AppColors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // ---------- SONG DETAILS CARD ----------
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.secondaryColor
                              .withOpacity(0.4), width: 1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "SONG DETAILS",
                              style: GoogleFonts.roboto(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.scoreWrongColor,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _DetailRow(label: "Song Name",
                                value: "${currentClip.songName}"),
                            const Divider(height: 24),
                             _DetailRow(label: "Movie Name",
                                value: "${currentClip.ClipMovieName}"),
                            const Divider(height: 24),
                            _DetailRow(label: "Year", value: "${currentClip.ClipYear}"),
                            const Divider(height: 24),
                            _DetailRow(label: "Singer", value: "${currentClip.ClipSinger}"),
                            const Divider(height: 24),
                            _DetailRow(
                                label: "Composer", value: "${currentClip.ClipComposer}"),
                            const Divider(height: 24),
                            _DetailRow(label: "Lyricist", value: "${currentClip.ClipLyricist}"),
                          ],
                        ),
                      ),


                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _ScoreColumn extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String label;
  final String value;
  final String caption;

  const _ScoreColumn({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.label,
    required this.value,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(shape: BoxShape.circle, color: iconBackground),
          alignment: Alignment.center,
          child: Icon(icon, color: iconColor, size: 24),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.roboto(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primaryColor),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.roboto(fontSize: 28, fontWeight: FontWeight.bold, color: iconColor),
        ),
        const SizedBox(height: 2),
        Text(
          caption,
          style: GoogleFonts.roboto(fontSize: 13, color: AppColors.grey),
        ),
      ],
    );
  }
}

/// Reusable label/value row used in the Song Details card.
class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: AppColors.grey, fontSize: 14),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: AppColors.primaryColor,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
            softWrap: true,
          ),
        ),
      ],
    );
  }
}

