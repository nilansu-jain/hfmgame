import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:gaanap_admin_new/models/final_scoreboard_model.dart';
import 'package:gaanap_admin_new/res/color/colors.dart';
import 'package:gaanap_admin_new/res/images/images.dart';
import 'package:gaanap_admin_new/views/finalscorecard/widget/scores.dart';
import 'package:gaanap_admin_new/views/finalscorecard/widget/winner_ribbon_widget.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../config/app_url.dart';
import '../../config/routes/routes_name.dart';
import '../../services/session_controller/session_controller.dart';
import '../../services/storage/local_storage.dart';
import '../../utils/Utils.dart';
import 'package:confetti/confetti.dart';

class FinalScorecard extends StatefulWidget  {
  final String gameid;
  const FinalScorecard({Key? key,required this.gameid}) : super(key: key);

  @override
  State<FinalScorecard> createState() => _FinalScorecardState();
}

class _FinalScorecardState extends State<FinalScorecard> {
  late FirebaseDatabase db1;
  late DatabaseReference dbref;
  var fireData;
  late StreamSubscription<DatabaseEvent>? dbSub;

  String name= '';
  List<FinalScoreModel> finalScoreList = [];
  int extraItemCount=0;

  late ConfettiController _leftConfettiController;
  late ConfettiController _rightConfettiController;

  @override
  void initState() {
    // TODO: implement initState
    super.initState();
    _leftConfettiController = ConfettiController(
      duration: const Duration(seconds: 5),
    );

    _rightConfettiController = ConfettiController(
      duration: const Duration(seconds: 5),
    );

    db1 = FirebaseDatabase.instanceFor(
      app: Firebase.app(),
      databaseURL: AppUrl.firebaseUrl,
    );
    dbref = db1.ref(AppUrl.fireDatabaseName);
    fireDataManage();


    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _leftConfettiController.play();
      _rightConfettiController.play();
    });

  }
  @override
  void dispose() {
    dbSub?.cancel();
    _leftConfettiController.dispose();
    _rightConfettiController.dispose();
    super.dispose();
  }

  fireDataManage() async{
    dbSub = dbref.onValue.listen((event) {
      final data = event.snapshot.value;
      fireData=data;
      debugPrint("🔥 REALTIME DATA: $data");
      if(fireData != null){
        var clipscreen = fireData["globalClipScreenChange"];
        var globalFinalScoreboard = fireData["globalFinalScoreboard"];



        if(clipscreen != null){
          if(globalFinalScoreboard != null && globalFinalScoreboard['data'] != null){
            final rawFinalScoreData =
            fireData["globalFinalScoreboard"]?["data"];

            buildFinalScoreboard(rawFinalScoreData);
          }
          // context.read<EventBloc>().add(GetClipInfoEvent(clip_id: clipscreen["data"]["clip_id"].toString()));
        }else{
          dbSub?.cancel();
          logout(context);

        }

      }


    });

  }


  void buildFinalScoreboard(dynamic rawData) {
    if (rawData == null) return;

    final List<Map<String, dynamic>> tempList = [];

    // 🔹 Handle MAP
    if (rawData is Map) {
      for (final value in rawData.values) {
        if (value is Map) {
          tempList.add(Map<String, dynamic>.from(value));
        }
      }
    }

    // 🔹 Handle LIST
    else if (rawData is List) {
      for (final item in rawData) {
        if (item is Map) {
          tempList.add(Map<String, dynamic>.from(item));
        }
      }
    }

    // ❌ No data
    if (tempList.isEmpty) return;

    // 🔥 Sort by totalScore DESC
    tempList.sort((a, b) {
      final scoreA = a["totalScore"] ?? 0;
      final scoreB = b["totalScore"] ?? 0;
      return scoreB.compareTo(scoreA);
    });

    // ✅ Convert to model list
    finalScoreList = tempList
        .map((e) => FinalScoreModel.fromJson(e))
        .toList();

    // debugPrint("Final Scoreboard = ${finalScoreList.length}");
    extraItemCount =
    finalScoreList.length > 3 ? finalScoreList.length - 3 : 0;

    if (mounted) {
      setState(() {});
    }
  }


  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Scaffold(
        body: Stack(
          children: [
            Column(
              children: [
                Container(
                  height: MediaQuery.of(context).size.height * .45,
                  width: MediaQuery.of(context).size.width,
                  decoration: const BoxDecoration(
                    color: AppColors.primaryColor,
                    borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(30),
                      bottomRight: Radius.circular(30),
                    ),
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      RichText(
                        textAlign: TextAlign.center,
                        text: TextSpan(
                          children: [
                            TextSpan(
                              text: "Final Scorecard ",
                              style: GoogleFonts.roboto(
                                fontSize: 25,
                                fontWeight: FontWeight.w400,
                                height: 1.0,
                                color: Colors.white,
                              ),
                            ),
                            TextSpan(
                              text: "(Top 10 players) ",
                              style: GoogleFonts.roboto(
                                fontSize: 20,
                                fontWeight: FontWeight.w400,
                                height: 1.0,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Image.asset(AppImages.crown),
                      Row(
                        children: [
                          Expanded(
                            child: WinnerRibbonWidget(
                              ribbonImage: AppImages.ribbon2,
                              name: finalScoreList.length > 1
                                  ? finalScoreList[1].fullName
                                  : "No User",
                              score: finalScoreList.length > 1
                                  ? finalScoreList[1].totalScore
                                  : 0,
                              profileImage: finalScoreList.length > 1
                                  ? finalScoreList[1].profilePhoto
                                  : "",
                              topMargin: 60,
                              rank: 2,
                              rankColor: AppColors.rightAnswerColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: WinnerRibbonWidget(
                              ribbonImage: AppImages.ribbon1,
                              name: finalScoreList.isNotEmpty
                                  ? finalScoreList[0].fullName
                                  : "No User",
                              score: finalScoreList.isNotEmpty
                                  ? finalScoreList[0].totalScore
                                  : 0,
                              profileImage: finalScoreList.isNotEmpty
                                  ? finalScoreList[0].profilePhoto
                                  : "",
                              rank: 1,
                              rankColor: AppColors.op3Color,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: WinnerRibbonWidget(
                              ribbonImage: AppImages.ribbon3,
                              name: finalScoreList.length > 2
                                  ? finalScoreList[2].fullName
                                  : "No User",
                              score: finalScoreList.length > 2
                                  ? finalScoreList[2].totalScore
                                  : 0,
                              profileImage: finalScoreList.length > 2
                                  ? finalScoreList[2].profilePhoto
                                  : "",
                              topMargin: 80,
                              rank: 3,
                              rankColor: AppColors.blue,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Visibility(
                  // visible: extraItemCount > 0,
                  visible: false,
                  child: Expanded(
                    child: Container(
                      color: AppColors.white,
                      margin: const EdgeInsets.only(top: 10),
                      child: ListView.separated(
                        itemCount: extraItemCount,
                        itemBuilder: (context, index) {
                          return Scores(
                            model: finalScoreList[index + 3],
                            index: index,
                          );
                        },
                        separatorBuilder: (context, index) {
                          return Container(
                            height: 1,
                            width: MediaQuery.of(context).size.width,
                            margin: const EdgeInsets.symmetric(
                              horizontal: 30,
                              vertical: 5,
                            ),
                            color: Colors.grey.shade300,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),

            /// Left-side confetti launcher.
            IgnorePointer(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConfettiWidget(
                  confettiController: _leftConfettiController,
                  blastDirection: pi / 4,
                  blastDirectionality: BlastDirectionality.directional,
                  emissionFrequency: 0.06,
                  numberOfParticles: 16,
                  maxBlastForce: 28,
                  minBlastForce: 12,
                  gravity: 0.22,
                  shouldLoop: false,
                  colors: const [
                    Colors.yellow,
                    Colors.orange,
                    Colors.red,
                    Colors.blue,
                    Colors.purple,
                    Colors.pink,
                    Colors.green,
                  ],
                ),
              ),
            ),

            /// Right-side confetti launcher.
            IgnorePointer(
              child: Align(
                alignment: Alignment.topRight,
                child: ConfettiWidget(
                  confettiController: _rightConfettiController,
                  blastDirection: (3 * pi) / 4,
                  blastDirectionality: BlastDirectionality.directional,
                  emissionFrequency: 0.06,
                  numberOfParticles: 16,
                  maxBlastForce: 28,
                  minBlastForce: 12,
                  gravity: 0.22,
                  shouldLoop: false,
                  colors: const [
                    Colors.yellow,
                    Colors.orange,
                    Colors.red,
                    Colors.blue,
                    Colors.purple,
                    Colors.pink,
                    Colors.green,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
