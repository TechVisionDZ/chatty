package chatty.techvisiondz.com.core.util

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RegistrationValidationTest {
    private val valid = RegistrationForm(
        firstName = "Younes",
        lastName = "Meliani",
        username = "younes_dz",
        age = "25",
        gender = "male",
        phoneNumber = "+213555123456",
        country = "Algeria",
        email = "younes@example.com",
        password = "password123",
        confirmPassword = "password123",
    )

    @Test
    fun validFormPassesEveryStep() {
        (0..3).forEach { step ->
            assertNull("step $step", validateRegistrationStep(step, valid))
        }
    }

    @Test
    fun namesAndUsernameAreValidated() {
        assertTrue(validateRegistrationStep(0, valid.copy(firstName = " "))!!.contains("First name"))
        assertTrue(validateRegistrationStep(0, valid.copy(username = "ab"))!!.contains("Username"))
        assertTrue(validateRegistrationStep(0, valid.copy(username = "bad name"))!!.contains("Username"))
    }

    @Test
    fun demographicsAreValidated() {
        assertTrue(validateRegistrationStep(1, valid.copy(age = "12"))!!.contains("13"))
        assertTrue(validateRegistrationStep(1, valid.copy(age = "abc"))!!.contains("number"))
        assertTrue(validateRegistrationStep(1, valid.copy(gender = ""))!!.contains("gender"))
    }

    @Test
    fun contactAndCredentialsAreValidated() {
        assertTrue(validateRegistrationStep(2, valid.copy(phoneNumber = "123"))!!.contains("phone"))
        assertTrue(validateRegistrationStep(2, valid.copy(country = ""))!!.contains("Country"))
        assertTrue(validateRegistrationStep(3, valid.copy(email = "bad"))!!.contains("email"))
        assertTrue(validateRegistrationStep(3, valid.copy(confirmPassword = "other"))!!.contains("match"))
    }

    @Test
    fun phoneIsNormalizedToE164() {
        assertEquals("+213555123456", normalizePhoneNumber("00213 555-123-456"))
        assertEquals("+15551234567", normalizePhoneNumber("+1 (555) 123-4567"))
        assertNull(normalizePhoneNumber(""))
        assertNull(normalizePhoneNumber("+0123456789"))
    }
}
