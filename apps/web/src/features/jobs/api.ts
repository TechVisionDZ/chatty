import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export const JOB_CATEGORIES = [
  'Technology',
  'Engineering',
  'Sales & Marketing',
  'Customer Support',
  'Finance & Accounting',
  'Education',
  'Healthcare',
  'Construction & Trades',
  'Hospitality & Tourism',
  'Transport & Logistics',
  'Creative & Design',
  'Other',
] as const;

export const EMPLOYMENT_TYPES = [
  { value: 'full_time', label: 'Full time' },
  { value: 'part_time', label: 'Part time' },
  { value: 'contract', label: 'Contract' },
  { value: 'temporary', label: 'Temporary' },
  { value: 'internship', label: 'Internship' },
  { value: 'volunteer', label: 'Volunteer' },
  { value: 'other', label: 'Other' },
] as const;

export const JOB_STATUSES = ['open', 'closed', 'filled', 'expired'] as const;
export type JobStatus = (typeof JOB_STATUSES)[number];

export interface JobListing {
  readonly id: string;
  readonly employer_id: string;
  readonly employer_username: string;
  readonly employer_display_name: string;
  readonly employer_avatar_url: string | null;
  readonly employer_verified: boolean;
  readonly title: string;
  readonly company_name: string;
  readonly description: string;
  readonly category: string;
  readonly country: string | null;
  readonly city: string | null;
  readonly employment_type: string;
  readonly salary_min: number | null;
  readonly salary_max: number | null;
  readonly currency: string | null;
  readonly requirements: string | null;
  readonly contact_email: string | null;
  readonly contact_phone: string | null;
  readonly apply_url: string | null;
  readonly application_instructions: string | null;
  readonly allow_chatty_apply: boolean;
  readonly status: JobStatus;
  readonly expires_at: string | null;
  readonly created_at: string;
  readonly updated_at: string;
  readonly my_application_id: string | null;
  readonly my_application_status: string | null;
  readonly total_count: number;
}

export interface JobApplication {
  readonly id: string;
  readonly job_id: string;
  readonly applicant_id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
  readonly cover_letter: string | null;
  readonly resume_url: string | null;
  readonly status: string;
  readonly created_at: string;
  readonly updated_at: string;
}

export interface JobFilters {
  readonly query?: string;
  readonly category?: string;
  readonly country?: string;
  readonly employmentType?: string;
  readonly status?: string;
  readonly limit?: number;
  readonly offset?: number;
}

export async function fetchJobs(filters: JobFilters = {}): Promise<JobListing[]> {
  const { data, error } = await supabase.rpc('get_jobs', {
    p_query: filters.query?.trim() || null,
    p_category: filters.category || null,
    p_country: filters.country?.trim() || null,
    p_employment_type: filters.employmentType || null,
    p_status: filters.status || null,
    p_limit: filters.limit ?? 24,
    p_offset: filters.offset ?? 0,
  });
  throwIfError(error);
  return (data ?? []) as unknown as JobListing[];
}

export async function fetchJob(id: string): Promise<JobListing | null> {
  const rows = await fetchJobs({ limit: 60 });
  return rows.find((row) => row.id === id) ?? null;
}

export interface CreateJobInput {
  readonly title: string;
  readonly companyName: string;
  readonly description: string;
  readonly category: string;
  readonly country: string;
  readonly city: string;
  readonly employmentType: string;
  readonly salaryMin: string;
  readonly salaryMax: string;
  readonly currency: string;
  readonly requirements: string;
  readonly contactEmail: string;
  readonly contactPhone: string;
  readonly applyUrl: string;
  readonly applicationInstructions: string;
  readonly allowChattyApply: boolean;
  readonly expiresAt: string | null;
}

export async function createJob(input: CreateJobInput): Promise<string> {
  const { data, error } = await supabase
    .from('jobs')
    .insert({
      employer_id: (await supabase.auth.getUser()).data.user?.id,
      title: input.title.trim(),
      company_name: input.companyName.trim(),
      description: input.description.trim(),
      category: input.category.trim(),
      country: input.country.trim() || null,
      city: input.city.trim() || null,
      employment_type: input.employmentType,
      salary_min: input.salaryMin.trim() ? Number(input.salaryMin) : null,
      salary_max: input.salaryMax.trim() ? Number(input.salaryMax) : null,
      currency: input.currency.trim().toUpperCase() || 'USD',
      requirements: input.requirements.trim() || null,
      contact_email: input.contactEmail.trim() || null,
      contact_phone: input.contactPhone.trim() || null,
      apply_url: input.applyUrl.trim() || null,
      application_instructions: input.applicationInstructions.trim() || null,
      allow_chatty_apply: input.allowChattyApply,
      expires_at: input.expiresAt ? new Date(input.expiresAt).toISOString() : null,
    })
    .select('id')
    .single();
  throwIfError(error);
  if (!data) {
    throw new Error('Job creation returned no identifier.');
  }
  return (data as unknown as { id: string }).id;
}

export async function updateJob(
  jobId: string,
  patch: Partial<{
    title: string;
    company_name: string;
    description: string;
    category: string;
    country: string | null;
    city: string | null;
    employment_type: string;
    salary_min: number | null;
    salary_max: number | null;
    currency: string | null;
    requirements: string | null;
    contact_email: string | null;
    contact_phone: string | null;
    apply_url: string | null;
    application_instructions: string | null;
    allow_chatty_apply: boolean;
    status: JobStatus;
    expires_at: string | null;
  }>,
): Promise<void> {
  const { error } = await supabase.from('jobs').update(patch).eq('id', jobId);
  throwIfError(error);
}

export async function deleteJob(jobId: string): Promise<void> {
  const { error } = await supabase.from('jobs').delete().eq('id', jobId);
  throwIfError(error);
}

export async function applyToJob(
  jobId: string,
  coverLetter: string,
  resumeUrl: string,
): Promise<string> {
  const { data, error } = await supabase.rpc('apply_to_job', {
    p_job_id: jobId,
    p_cover_letter: coverLetter.trim() || null,
    p_resume_url: resumeUrl.trim() || null,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Application could not be submitted.');
  }
  return data;
}

export async function withdrawJobApplication(applicationId: string): Promise<void> {
  const { error } = await supabase.rpc('withdraw_job_application', {
    p_application_id: applicationId,
  });
  throwIfError(error);
}

export async function updateJobApplicationStatus(
  applicationId: string,
  status: 'reviewed' | 'shortlisted' | 'rejected' | 'hired',
): Promise<void> {
  const { error } = await supabase.rpc('update_job_application_status', {
    p_application_id: applicationId,
    p_status: status,
  });
  throwIfError(error);
}

export async function listJobApplications(jobId: string): Promise<JobApplication[]> {
  const { data, error } = await supabase.rpc('list_job_applications', { p_job_id: jobId });
  throwIfError(error);
  return (data ?? []) as unknown as JobApplication[];
}
