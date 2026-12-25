import React from 'react';

export interface UserProfileProps {
  username: string;
  displayName: string;
  bio?: string | undefined;
  avatarUrl?: string | undefined;
  followersCount: number;
  followingCount: number;
  isPrivate?: boolean;
}

export const UserProfileCard: React.FC<UserProfileProps> = ({
  username,
  displayName,
  bio,
  avatarUrl,
  followersCount,
  followingCount,
  isPrivate = false,
}) => {
  return (
    <div className="glass-card mx-auto w-full max-w-md rounded-2xl p-6">
      <div className="flex items-center space-x-4">
        <div className="relative">
          {avatarUrl ? (
            <img
              src={avatarUrl}
              alt={displayName}
              className="h-16 w-16 rounded-full object-cover ring-2 ring-electric-blue-500/30"
            />
          ) : (
            <div className="flex h-16 w-16 items-center justify-center rounded-full bg-gradient-to-tr from-electric-blue-500 to-ice-cyan-500 text-xl font-bold text-white">
              {displayName.charAt(0).toUpperCase()}
            </div>
          )}
          {isPrivate && (
            <span className="absolute right-0 bottom-0 rounded-full border border-slate-700 bg-slate-800 px-1.5 py-0.5 text-xs text-slate-200">
              Private
            </span>
          )}
        </div>
        <div>
          <h2 className="text-xl font-bold tracking-tight">{displayName}</h2>
          <p className="text-sm text-slate-500 dark:text-slate-400">@{username}</p>
        </div>
      </div>

      {bio && <p className="mt-4 text-sm text-slate-700 dark:text-slate-300">{bio}</p>}

      <div className="mt-6 flex space-x-6 border-t border-slate-200/50 pt-4 dark:border-slate-800/50">
        <div>
          <span className="font-bold text-slate-900 dark:text-white">{followersCount}</span>{' '}
          <span className="text-sm text-slate-500 dark:text-slate-400">Followers</span>
        </div>
        <div>
          <span className="font-bold text-slate-900 dark:text-white">{followingCount}</span>{' '}
          <span className="text-sm text-slate-500 dark:text-slate-400">Following</span>
        </div>
      </div>
    </div>
  );
};
