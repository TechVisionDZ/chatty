import { describe, expect, it } from 'vitest';

import {
  EMPTY_REGISTRATION,
  normalizePhoneNumber,
  registrationMetadata,
  validateAllRegistration,
  validateRegistrationStep,
  type RegistrationData,
} from './registration';

const valid: RegistrationData = {
  ...EMPTY_REGISTRATION,
  firstName: 'Younes',
  lastName: 'Meliani',
  username: 'younes_dz',
  age: '25',
  gender: 'male',
  phoneNumber: '+213555123456',
  country: 'Algeria',
  email: 'younes@example.com',
  password: 'password123',
  confirmPassword: 'password123',
};

describe('registration validation', () => {
  it('accepts complete valid data', () => {
    expect(validateAllRegistration(valid)).toBeNull();
  });

  it('requires names and a valid username in step 0', () => {
    expect(validateRegistrationStep(0, { ...valid, firstName: ' ' })).toMatch(/First name/);
    expect(validateRegistrationStep(0, { ...valid, username: 'ab' })).toMatch(/Username/);
    expect(validateRegistrationStep(0, { ...valid, username: 'bad name' })).toMatch(/Username/);
  });

  it('enforces age and gender in step 1', () => {
    expect(validateRegistrationStep(1, { ...valid, age: '12' })).toMatch(/13/);
    expect(validateRegistrationStep(1, { ...valid, age: 'abc' })).toMatch(/number/);
    expect(validateRegistrationStep(1, { ...valid, gender: '' })).toMatch(/gender/);
  });

  it('validates international phone number and country in step 2', () => {
    expect(validateRegistrationStep(2, { ...valid, phoneNumber: '123' })).toMatch(/phone/);
    expect(validateRegistrationStep(2, { ...valid, country: '' })).toMatch(/Country/);
  });

  it('validates email and matching passwords in step 3', () => {
    expect(validateRegistrationStep(3, { ...valid, email: 'not-an-email' })).toMatch(/email/);
    expect(
      validateRegistrationStep(3, { ...valid, password: 'short', confirmPassword: 'short' }),
    ).toMatch(/8 characters/);
    expect(validateRegistrationStep(3, { ...valid, confirmPassword: 'other' })).toMatch(
      /do not match/,
    );
  });
});

describe('phone formatting', () => {
  it('normalizes spaces, dashes and 00 prefixes to E.164', () => {
    expect(normalizePhoneNumber('00213 555-123-456')).toBe('+213555123456');
    expect(normalizePhoneNumber('+1 (555) 123-4567')).toBe('+15551234567');
  });

  it('rejects invalid numbers', () => {
    expect(normalizePhoneNumber('')).toBeNull();
    expect(normalizePhoneNumber('12')).toBeNull();
    expect(normalizePhoneNumber('+0123456789')).toBeNull();
  });
});

describe('registration metadata', () => {
  it('maps fields for the signup trigger with normalized phone and display name', () => {
    const metadata = registrationMetadata({ ...valid, phoneNumber: '00213555123456' });
    expect(metadata).toMatchObject({
      username: 'younes_dz',
      display_name: 'Younes Meliani',
      first_name: 'Younes',
      last_name: 'Meliani',
      age: 25,
      gender: 'male',
      phone_number: '+213555123456',
      country: 'Algeria',
    });
  });
});
