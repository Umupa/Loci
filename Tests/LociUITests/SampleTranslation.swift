import LociModel

extension Sample {
  /// The Borg article's passages in Chinese, keyed by their Markdown as the host sends them.
  static func borgInChinese() throws -> ArticleTranslation {
    try ArticleTranslation(
      language: "zh-Hans",
      passages: [
        .init(source: "# Large-scale cluster management at Google with Borg", text: "# 用 Borg 在 Google 做大规模集群管理"),
        .init(source: "Large-scale cluster management at Google with Borg", text: "用 Borg 在 Google 做大规模集群管理"),
        .init(
          source:
            "Google’s Borg system is a cluster manager that runs hundreds of thousands of jobs, from many thousands "
            + "of different applications, across a number of clusters each with up to tens of thousands of machines.",
          text: "Google 的 Borg 系统是一个集群管理器，运行着来自数千个不同应用的数十万个作业，分布在多个集群上，每个集群多达数万台机器。"),
        .init(
          source:
            "It achieves high utilization by combining admission control, efficient task-packing, over-commitment, "
            + "and machine sharing with process-level performance isolation.",
          text: "它把准入控制、高效的任务装箱、超额分配，以及带进程级性能隔离的机器共享结合起来，实现了很高的利用率。"),
      ])
  }

  static let promptBlock = """
    ```
    You are a patient systems tutor. Read the excerpt in <paper> and explain it to {{audience}}.
    - Start with the problem Borg solves.
    - Then name the two ideas that matter most.
    ```
    """

  /// The Borg article with sections, a list, a prompt set as a code block and a code block, for the bilingual reader.
  static let borgLonger = """
    Large-scale cluster management at Google with Borg

    Google’s Borg system is a cluster manager that runs hundreds of thousands of jobs, from many thousands \
    of different applications, across a number of clusters each with up to tens of thousands of machines.

    It achieves high utilization by combining admission control, efficient task-packing, over-commitment, \
    and machine sharing with process-level performance isolation.

    ## What users see

    Borg hides the details of resource management and failure handling, so its users can focus on \
    application development instead.

    - Jobs declare their resource needs up front.
    - Tasks restart automatically when a machine fails.

    ## Asking a model about it

    \(promptBlock)

    ```python
    summary = client.messages.create(model="claude", max_tokens=800)
    ```
    """

  /// `borgLonger` in Chinese.
  static func borgLongerInChinese() throws -> ArticleTranslation {
    let short = try borgInChinese().passages
    return try ArticleTranslation(
      language: "zh-Hans",
      passages: short + [
        .init(source: "## What users see", text: "## 用户看到的"),
        .init(
          source:
            "Borg hides the details of resource management and failure handling, so its users can focus on "
            + "application development instead.",
          text: "Borg 把资源管理和故障处理的细节藏了起来，用户因此可以专心开发应用。"),
        .init(source: "Jobs declare their resource needs up front.", text: "作业事先声明自己需要多少资源。"),
        .init(source: "Tasks restart automatically when a machine fails.", text: "机器出故障时，任务自动重启。"),
        .init(source: "## Asking a model about it", text: "## 让模型来讲"),
        .init(
          source: promptBlock,
          text: """
            ```
            你是一位耐心的系统课导师。读 <paper> 里的节选，讲给 {{audience}} 听。
            - 先讲 Borg 要解决的问题。
            - 再说出最要紧的两个想法。
            ```
            """),
      ])
  }
}
