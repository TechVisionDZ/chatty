export interface RegistrationData {
  readonly firstName: string;
  readonly lastName: string;
  readonly username: string;
  readonly age: string;
  readonly gender: string;
  readonly phoneNumber: string;
  readonly country: string;
  readonly email: string;
  readonly password: string;
  readonly confirmPassword: string;
}

export const EMPTY_REGISTRATION: RegistrationData = {
  firstName: '',
  lastName: '',
  username: '',
  age: '',
  gender: '',
  phoneNumber: '',
  country: '',
  email: '',
  password: '',
  confirmPassword: '',
};

export const GENDER_OPTIONS: readonly { readonly value: string; readonly label: string }[] = [
  { value: 'male', label: 'Male' },
  { value: 'female', label: 'Female' },
  { value: 'other', label: 'Other' },
  { value: 'prefer_not_to_say', label: 'Prefer not to say' },
];

export const REGISTRATION_STEPS = [
  'Personal information',
  'Demographics',
  'Contact information',
  'Account credentials',
  'Review',
] as const;

/**
 * Normalizes an international phone number to E.164 (+[country code][number]).
 * Returns null when the value cannot be a valid international number.
 */
export function normalizePhoneNumber(raw: string): string | null {
  const trimmed = raw.trim();
  if (!trimmed) {
    return null;
  }
  let digits = trimmed.replace(/[\s().-]/g, '');
  if (digits.startsWith('00')) {
    digits = `+${digits.slice(2)}`;
  }
  if (!digits.startsWith('+')) {
    digits = `+${digits}`;
  }
  if (!/^\+[1-9][0-9]{6,14}$/.test(digits)) {
    return null;
  }
  return digits;
}

export function formatPhonePreview(raw: string): string {
  return normalizePhoneNumber(raw) ?? raw.trim();
}

export function validateRegistrationStep(
  step: number,
  data: RegistrationData,
): string | null {
  switch (step) {
    case 0: {
      const first = data.firstName.trim();
      const last = data.lastName.trim();
      if (!first) return 'First name is required.';
      if (first.length > 60) return 'First name is too long.';
      if (!last) return 'Last name is required.';
      if (last.length > 60) return 'Last name is too long.';
      if (!/^[a-zA-Z0-9_]{3,30}$/.test(data.username.trim())) {
        return 'Username must be 3–30 characters: letters, numbers and underscore only.';
      }
      return null;
    }
    case 1: {
      if (!/^[0-9]{1,3}$/.test(data.age.trim())) return 'Enter your age as a number.';
      const age = Number(data.age.trim());
      if (age < 13 || age > 120) return 'You must be at least 13 years old to use Chatty.';
      if (!GENDER_OPTIONS.some((option) => option.value === data.gender)) {
        return 'Select a gender option.';
      }
      return null;
    }
    case 2: {
      if (!normalizePhoneNumber(data.phoneNumber)) {
        return 'Enter a valid international phone number, for example +213555123456.';
      }
      if (!data.country.trim()) return 'Country is required.';
      if (data.country.trim().length > 80) return 'Country name is too long.';
      return null;
    }
    case 3: {
      const email = data.email.trim();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return 'Enter a valid email address.';
      if (data.password.length < 8) return 'Password must be at least 8 characters.';
      if (data.password !== data.confirmPassword) return 'Passwords do not match.';
      return null;
    }
    default:
      return null;
  }
}

export function validateAllRegistration(data: RegistrationData): string | null {
  for (let step = 0; step < 4; step += 1) {
    const error = validateRegistrationStep(step, data);
    if (error) {
      return error;
    }
  }
  return null;
}

/** Metadata sent to Supabase Auth; the signup trigger copies it to profiles. */
export function registrationMetadata(data: RegistrationData): Record<string, unknown> {
  const first = data.firstName.trim();
  const last = data.lastName.trim();
  return {
    username: data.username.trim(),
    display_name: `${first} ${last}`.trim() || data.username.trim(),
    first_name: first,
    last_name: last,
    age: Number(data.age.trim()),
    gender: data.gender,
    phone_number: normalizePhoneNumber(data.phoneNumber),
    country: data.country.trim(),
  };
}
