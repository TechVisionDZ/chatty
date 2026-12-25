-- ============================================================================
-- Migration: 20260301000004_storage_policies.sql
-- Description: Supabase Storage buckets and RLS access policies for avatars and covers
-- ============================================================================

-- 1. Create storage buckets if not present
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
    ('avatars', 'avatars', true, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp']),
    ('covers', 'covers', true, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE SET public = EXCLUDED.public;

-- 2. Storage RLS Policies for avatars and covers
CREATE POLICY "Public storage read access for avatars and covers"
    ON storage.objects FOR SELECT
    USING (bucket_id IN ('avatars', 'covers'));

CREATE POLICY "Authenticated users can upload own avatars and covers"
    ON storage.objects FOR INSERT
    WITH CHECK (
        bucket_id IN ('avatars', 'covers') AND
        auth.role() = 'authenticated' AND
        (storage.foldername(name))[1] = auth.uid()::TEXT
    );

CREATE POLICY "Users can update own avatars and covers"
    ON storage.objects FOR UPDATE
    USING (
        bucket_id IN ('avatars', 'covers') AND
        auth.role() = 'authenticated' AND
        (storage.foldername(name))[1] = auth.uid()::TEXT
    );

CREATE POLICY "Users can delete own avatars and covers"
    ON storage.objects FOR DELETE
    USING (
        bucket_id IN ('avatars', 'covers') AND
        auth.role() = 'authenticated' AND
        (storage.foldername(name))[1] = auth.uid()::TEXT
    );
