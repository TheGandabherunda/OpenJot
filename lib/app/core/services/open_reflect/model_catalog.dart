/// On-demand downloads for OpenReflect. Nothing here is bundled in the APK.
///
/// Sizes and SHA-256 values are the Hugging Face LFS records for each file
/// (checked 2026-12-12); a download is only used after its hash matches.
enum ReflectAssetKind { llm, voicePack }

class ReflectCatalogEntry {
  final String id;
  final ReflectAssetKind kind;
  final String displayName;
  final String family; // 'Llama 3.2' | 'Qwen3' | voice
  final double paramsBillions;
  final String quant;
  final String url;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final String licence;
  final String licenceUrl;

  /// Prompt format passed to the engine ('llama3', 'chatml').
  final String? chatTemplate;

  /// Smallest total phone RAM (MB) this is recommended for.
  final int minRamMb;

  /// ~1B models get the compact single-mode prompt.
  bool get isSmall => paramsBillions < 1.5;

  const ReflectCatalogEntry({
    required this.id,
    required this.kind,
    required this.displayName,
    required this.family,
    required this.paramsBillions,
    required this.quant,
    required this.url,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.licence,
    required this.licenceUrl,
    required this.minRamMb,
    this.chatTemplate,
  });
}

class ReflectModelCatalog {
  ReflectModelCatalog._();

  static const String _hf = 'https://huggingface.co';

  /// Default family. Qwen3 clearly beat Llama 3.2 on the red-team prompts
  /// (benchmark 2026-12-12: Qwen3 4B 8/15, 1.7B 5/15 vs Llama 3B 1/15, 1B 0/15).
  static const String defaultFamily = 'Qwen3';

  /// Qwen3 first (recommended), then Llama 3.2 as manual, never-recommended
  /// alternatives for people who already downloaded one.
  static const List<ReflectCatalogEntry> languageModels = <ReflectCatalogEntry>[
    // 4 GB phones: 0.6B rather than 1.7B. The 1.7B file is 1.3 GB and needs
    // roughly 1.7 GB of RAM while running, which risks the app being killed
    // on phones that report ~3.6 GB in total.
    ReflectCatalogEntry(
      id: 'qwen3-0.6b-q4km',
      kind: ReflectAssetKind.llm,
      displayName: 'Qwen3 0.6B',
      family: 'Qwen3',
      paramsBillions: 0.6,
      quant: 'Q4_K_M',
      url: '$_hf/bartowski/Qwen_Qwen3-0.6B-GGUF/resolve/main/Qwen_Qwen3-0.6B-Q4_K_M.gguf',
      fileName: 'Qwen_Qwen3-0.6B-Q4_K_M.gguf',
      sizeBytes: 484220320,
      sha256: '9acfc1e001311f34b4252001b626f2e466d592a42065f66571bff3790d4e1b14',
      licence: 'Apache-2.0',
      licenceUrl: '$_hf/Qwen/Qwen3-0.6B/blob/main/LICENSE',
      minRamMb: 4 * 1024,
      chatTemplate: 'chatml',
    ),
    ReflectCatalogEntry(
      id: 'qwen3-1.7b-q4km',
      kind: ReflectAssetKind.llm,
      displayName: 'Qwen3 1.7B',
      family: 'Qwen3',
      paramsBillions: 1.7,
      quant: 'Q4_K_M',
      url: '$_hf/bartowski/Qwen_Qwen3-1.7B-GGUF/resolve/main/Qwen_Qwen3-1.7B-Q4_K_M.gguf',
      fileName: 'Qwen_Qwen3-1.7B-Q4_K_M.gguf',
      sizeBytes: 1282439584,
      sha256: '72c5c3cb38fa32d5256e2fe30d03e7a64c6c79e668ad84057e3bd66e250b24fb',
      licence: 'Apache-2.0',
      licenceUrl: '$_hf/Qwen/Qwen3-1.7B/blob/main/LICENSE',
      minRamMb: 6 * 1024,
      chatTemplate: 'chatml',
    ),
    ReflectCatalogEntry(
      id: 'qwen3-4b-q4km',
      kind: ReflectAssetKind.llm,
      displayName: 'Qwen3 4B',
      family: 'Qwen3',
      paramsBillions: 4.0,
      quant: 'Q4_K_M',
      url: '$_hf/bartowski/Qwen_Qwen3-4B-GGUF/resolve/main/Qwen_Qwen3-4B-Q4_K_M.gguf',
      fileName: 'Qwen_Qwen3-4B-Q4_K_M.gguf',
      sizeBytes: 2497280960,
      sha256: 'fbe1d5edd4ce802ae3ae7c7e4ab7d09789d697fdac1fc7929f8df4ca3c41bae3',
      licence: 'Apache-2.0',
      licenceUrl: '$_hf/Qwen/Qwen3-4B/blob/main/LICENSE',
      minRamMb: 8 * 1024,
      chatTemplate: 'chatml',
    ),
    ReflectCatalogEntry(
      id: 'llama-3.2-1b-q4km',
      kind: ReflectAssetKind.llm,
      displayName: 'Llama 3.2 1B',
      family: 'Llama 3.2',
      paramsBillions: 1.2,
      quant: 'Q4_K_M',
      url: '$_hf/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
      fileName: 'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
      sizeBytes: 807694464,
      sha256: '6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83',
      licence: 'Llama 3.2 Community License — Built with Llama',
      licenceUrl: '$_hf/meta-llama/Llama-3.2-1B-Instruct/blob/main/LICENSE.txt',
      minRamMb: 4 * 1024,
      chatTemplate: 'llama3',
    ),
    ReflectCatalogEntry(
      id: 'llama-3.2-3b-q4km',
      kind: ReflectAssetKind.llm,
      displayName: 'Llama 3.2 3B',
      family: 'Llama 3.2',
      paramsBillions: 3.2,
      quant: 'Q4_K_M',
      url: '$_hf/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf',
      fileName: 'Llama-3.2-3B-Instruct-Q4_K_M.gguf',
      sizeBytes: 2019377696,
      sha256: '6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff',
      licence: 'Llama 3.2 Community License — Built with Llama',
      licenceUrl: '$_hf/meta-llama/Llama-3.2-3B-Instruct/blob/main/LICENSE.txt',
      minRamMb: 8 * 1024,
      chatTemplate: 'llama3',
    ),
  ];

  /// Optional offline voices (sherpa-onnx). Download-only: the sherpa-onnx
  /// runtime is NOT bundled, so these packs are stored for a future voice
  /// engine and are never required. Filled in once a pack is chosen and its
  /// hash pinned; an empty list hides the section.
  static const List<ReflectCatalogEntry> voicePacks = <ReflectCatalogEntry>[];

  static ReflectCatalogEntry? byId(String? id) {
    if (id == null) return null;
    for (final e in <ReflectCatalogEntry>[...languageModels, ...voicePacks]) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// RAM-tier recommendation: 4 GB → Qwen3 0.6B, 6 GB → Qwen3 1.7B,
  /// 8 GB+ → Qwen3 4B. Rounded-up RAM is used because phones report a little
  /// less than their marketed size (a "6 GB" phone reports ~5.6 GB).
  static ReflectCatalogEntry? recommendedFor(int totalRamMb, {String family = defaultFamily}) {
    final marketedGb = (totalRamMb / 1024).ceil();
    if (marketedGb < 4) return null;
    final tierMinMb = marketedGb >= 8
        ? 8 * 1024
        : marketedGb >= 6
            ? 6 * 1024
            : 4 * 1024;
    final candidates = languageModels.where((m) => m.minRamMb == tierMinMb).toList();
    if (candidates.isEmpty) return null;
    return candidates.firstWhere((m) => m.family == family, orElse: () => candidates.first);
  }

  /// Marketed RAM bucket in GB, as people know their phone.
  static int marketedRamGb(int totalRamMb) => (totalRamMb / 1024).ceil();
}
