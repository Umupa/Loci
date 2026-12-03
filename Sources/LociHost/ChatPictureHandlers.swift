import Foundation
import LociAgents
import LociMedia
import LociModel
import LociStore

/// The pictures sent with one message, kept beside its conversation.
struct KeptPictures {
  /// As the message shows them.
  var shown: [ChatPicture] = []
  /// As the agent is handed them.
  var handed: [AgentPicture] = []
  /// Where each is, as Loci's own tools reach it from the folder its session works in.
  var paths: [String] = []
}

extension LocalHost {
  /// Fits each upload to show a model and keeps it beside the conversation, in the order sent.
  func keepPictures(_ uploads: [Upload], in conversation: ConversationRef) async throws(HostError) -> KeptPictures {
    guard uploads.count <= ChatPicture.mostInAMessage else {
      throw .invalidRequest("a message carries at most \(ChatPicture.mostInAMessage) pictures")
    }
    var pictures: [(id: EntityID, picture: SentPicture)] = []
    for upload in uploads {
      guard let file = await hub.takeUpload(upload.id) else { throw .notFound("upload \(upload.id)") }
      let bytes = try attempt { try store.uploadedBytes(file) }
      store.letGoOfUpload(file)
      guard let picture = SentPicture(bytes) else {
        throw .invalidRequest("\(file.lastPathComponent) is not a picture")
      }
      pictures.append((upload.id, picture))
    }
    var kept = KeptPictures()
    let working = store.home(conversation.home).folder.resolvingSymlinksInPath().path(percentEncoded: false)
    for (id, picture) in pictures {
      let stored = try attempt {
        try store.keepChatPicture(picture.bytes, as: picture.fileExtension, id: id, in: conversation)
      }
      kept.shown.append(
        ChatPicture(id: id, fileExtension: picture.fileExtension, width: picture.width, height: picture.height))
      kept.handed.append(AgentPicture(file: stored.file, mediaType: picture.mediaType, bytes: picture.bytes))
      let full = stored.file.resolvingSymlinksInPath().path(percentEncoded: false)
      kept.paths.append(
        full.hasPrefix(working)
          ? String(full.dropFirst(working.count).drop { $0 == "/" })
          : AgentContext.path(stored.file, from: store.agentFolder))
    }
    return kept
  }

  public func chatPicture(_ command: ReadChatPicture) async throws(HostError) -> Data {
    try attempt { try store.chatPictureBytes(named: command.picture, in: command.conversation) }
  }
}
