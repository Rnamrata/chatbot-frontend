export type SourceType = 'file_upload' | 'youtube' | 'web' | 'unknown';

/** ready: searchable · processing: being added · outdated: old data stored without details */
export type SourceStatus = 'ready' | 'processing' | 'outdated';

/** One item of GET /sources. */
export interface LibrarySource {
  id: string;
  name: string;
  type: SourceType;
  /** File name or URL; null for the "older data" item. */
  source: string | null;
  chunks: number;
  status: SourceStatus;
  added_at: string | null;
  /** Its overview ("summarize this"): null when it has none yet. Older servers leave it out. */
  overview?: OverviewStatus | null;
}

export type OverviewStatus = 'ready' | 'building' | 'failed';

/** GET /sources/:id/overview. */
export interface SourceOverview {
  status: OverviewStatus | null;
  text: string | null;
  built_at: string | null;
  error: string | null;
}

export interface SourcesResponse {
  success: boolean;
  sources: LibrarySource[];
  total: number;
}

/**
 * POST /upload/file, /upload/youtube and /upload/web. Failures come back as HTTP 400 with `error`.
 * A source already in the library comes back with `reused: true` and nothing stored again.
 */
export interface UploadResponse {
  success: boolean;
  chunks_created?: number;
  reused?: boolean;
  source?: LibrarySource | null;
  /** Added from a chat: the sources that chat now answers from. Older servers leave it out. */
  session_source_ids?: string[];
  error?: string;
}

/** A source added from a chat, and what that chat now answers from (when the server says). */
export interface AddedToChat {
  source: LibrarySource | null;
  chatSourceIds?: string[];
}

export type AddKind = 'file' | 'youtube' | 'web';

/** Flask's MAX_UPLOAD_MB default. */
export const MAX_FILE_BYTES = 20 * 1024 * 1024;
export const FILE_TYPES = ['.pdf', '.txt', '.md'];