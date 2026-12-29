/// Every command and subscription another Mac may use, and how each travels. A type missing here cannot be
/// used remotely, and the architecture check fails until it is added.
public enum Wire {
  public static let commands: [CommandRoute] = [
    .writes(AddTextItem.self), .reads(ProbeLink.self), .reads(ReadImportChoice.self), .writes(AddLink.self),
    .writes(ImportMediaFile.self), .writes(ImportBook.self), .writes(DeleteItems.self),
    .reads(ReadBookContents.self), .reads(ReadBookFile.self, lane: .data),
    .writes(RestoreDeleted.self), .writes(RenameItem.self), .writes(SetCover.self),
    .reads(ListItems.self), .reads(ReadItemText.self), .reads(Search.self),
    .reads(ReadReadingState.self), .reads(ReadAllReadingStates.self),
    .writes(SaveReadingPosition.self), .writes(MarkRead.self),
    .writes(AddNote.self), .writes(SetNoteThought.self), .writes(SetWholeThought.self),
    .writes(DeleteNote.self),
    .reads(DataLocation.self), .reads(ReadRelaySettings.self), .writes(SetRelaySettings.self),
    .writes(RetryJob.self), .writes(PauseJob.self), .writes(CancelJob.self), .reads(ListJobs.self),
    .writes(TranslateArticle.self), .writes(TidyArticle.self),
    .writes(RecognizeTranscript.self), .writes(TranslateTranscript.self),
    .writes(RenameSpeaker.self), .reads(ReadMediaPage.self), .streams(ReadPlayback.self), .reads(ReadMediaSetup.self),
    .reads(DetectComponents.self), .writes(InstallComponent.self),
    .writes(DownloadSpeechModel.self), .writes(DeleteSpeechModel.self), .writes(SetSpeechModel.self),
    .writes(SetBrowserLogin.self), .writes(HandOverBrowserCookies.self), .writes(FreeMediaSpace.self),
    .writes(SaveMediaLocally.self),
    .reads(ReadCover.self, lane: .data), .reads(ReadItemPDF.self, lane: .data),
    .reads(ReadItemImage.self, lane: .data),
    .streams(ReadMediaFileInfo.self, lane: .data),
    .reads(ReadWebPicture.self, lane: .data),
    .streams(ReadMediaBytes.self, lane: .data),
    .writes(PickKeyPoints.self), .writes(PauseKeyPoints.self), .writes(ResumeKeyPoints.self),
    .writes(CancelKeyPoints.self), .writes(OfferKeyPoints.self),
    .writes(AskAboutItem.self), .writes(AnswerAgain.self), .writes(ClearChat.self),
    .reads(PreviewFollow.self), .writes(StartFollowing.self), .writes(StopFollowing.self),
    .writes(RestoreFollowing.self), .writes(SawFollow.self), .writes(RefreshFollow.self), .reads(FollowOfItem.self),
    .writes(ImportOPML.self),
  ]

  public static let subscriptions: [any Subscription.Type] = [
    AllItems.self, OneItem.self, ItemCover.self, NotesOn.self, AllJobs.self, ItemJob.self,
    ItemMedia.self, MediaSettings.self, HealthReport.self, StorageUse.self, ItemKeyPoints.self,
    AllKeyPointPicking.self, ItemChat.self, AllReadingStates.self, AvailableModels.self, AllFollows.self,
    OneFollow.self,
  ]

  private static let routesByName: [String: CommandRoute] = Dictionary(
    uniqueKeysWithValues: commands.map { ($0.name, $0) })

  /// The route of a command type, or `nil` when it is not registered.
  public static func route(of command: any Command.Type) -> CommandRoute? {
    routesByName[command.name]
  }

  /// The route of a command by name, or `nil` when it is not registered.
  public static func route(named name: String) -> CommandRoute? {
    routesByName[name]
  }
}

/// How one command travels between Macs.
public struct CommandRoute: Sendable {
  public let command: any RemoteCommand.Type
  public let effect: Effect
  public let lane: Lane

  public var name: String { command.name }

  public static func reads<C: RemoteCommand>(_ command: C.Type, lane: Lane = .control) -> CommandRoute {
    CommandRoute(command: command, effect: .reads, lane: lane)
  }

  public static func writes<C: RemoteCommand>(_ command: C.Type, lane: Lane = .control) -> CommandRoute {
    CommandRoute(command: command, effect: .writes, lane: lane)
  }

  public static func streams<C: RemoteCommand>(_ command: C.Type, lane: Lane = .control) -> CommandRoute {
    CommandRoute(command: command, effect: .streams, lane: lane)
  }

  public enum Effect: Sendable {
    /// The reply is kept, for reading while the Mac is offline.
    case reads
    /// Fails with `HostError.offline` while the Mac is offline.
    case writes
    /// A read whose reply is not worth keeping, such as a range of a video.
    case streams
  }
}

/// The control connection carries commands, subscriptions and their changes. The data connection carries
/// bytes: PDFs, covers, images, media ranges, uploads. A large download never holds up a conversation.
public enum Lane: String, Hashable, Codable, Sendable { case control, data }
