
part of 'event_bloc.dart';

class EventState extends Equatable {
  EventStatus apiStatus;
  String message;

  EventStatus gameDataStatus;
  String gameDataMessage;

  EventStatus clipInfoStatus;
  GetClipInfoModel? clipInfoModel;

  EventState({
    this.apiStatus = EventStatus.initial,
    this.message = '',
    this.gameDataStatus = EventStatus.initial,
    this.gameDataMessage = '',
    this.clipInfoStatus = EventStatus.initial,
    this.clipInfoModel,
  });

  EventState copyWith({
    EventStatus? apiStatus,
    String? message,
    EventStatus? gameDataStatus,
    String? gameDataMessage,
    EventStatus? clipInfoStatus,
    GetClipInfoModel? clipInfoModel,
  }) {
    return EventState(
      apiStatus: apiStatus ?? this.apiStatus,
      message: message ?? this.message,
      gameDataStatus: gameDataStatus ?? this.gameDataStatus,
      gameDataMessage: gameDataMessage ?? this.gameDataMessage,
      clipInfoStatus: clipInfoStatus ?? this.clipInfoStatus,
      clipInfoModel: clipInfoModel ?? this.clipInfoModel,
    );
  }

  @override
  List<Object?> get props => [
    apiStatus,
    message,
    gameDataStatus,
    gameDataMessage,
    clipInfoStatus,
    clipInfoModel,
  ];
}
