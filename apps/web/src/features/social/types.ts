export type RelationshipStatus = 'none' | 'pending' | 'accepted';

export interface UserProfile {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly bio: string | null;
  readonly avatar_url: string | null;
  readonly cover_url: string | null;
  readonly is_private: boolean;
  readonly followers_count: number;
  readonly following_count: number;
  readonly created_at: string;
}

export interface SearchUser {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly bio: string | null;
  readonly avatar_url: string | null;
  readonly is_private: boolean;
  readonly followers_count: number;
  readonly following_count: number;
  readonly relationship_status: RelationshipStatus;
  readonly created_at: string;
}

export interface SuggestedUser {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly bio: string | null;
  readonly avatar_url: string | null;
  readonly followers_count: number;
  readonly mutual_count: number;
  readonly created_at: string;
}

export interface FollowRequest {
  readonly follower_id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly created_at: string;
}

export interface ProfilePatch {
  readonly display_name?: string;
  readonly bio?: string | null;
  readonly avatar_url?: string | null;
  readonly cover_url?: string | null;
  readonly is_private?: boolean;
}
