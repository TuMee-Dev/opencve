"""
Custom adapters for user authentication and registration.
"""
from django.conf import settings
from allauth.account.adapter import DefaultAccountAdapter
from allauth.socialaccount.adapter import DefaultSocialAccountAdapter
from django.core.exceptions import ValidationError
from allauth.exceptions import ImmediateHttpResponse
from django.shortcuts import render
from django.http import HttpResponse


class RestrictEmailAdapter(DefaultAccountAdapter):
    """
    Restricts user registration to specific email domains.
    """

    def clean_email(self, email):
        """
        Validates that the email domain is in the allowed list.
        """
        email = super().clean_email(email)

        # Get allowed domains from settings
        allowed_domains = getattr(settings, 'ALLOWED_EMAIL_DOMAINS', [])

        if not allowed_domains:
            # If no domains configured, allow all
            return email

        # Extract domain from email
        try:
            domain = email.split('@')[1].lower()
        except IndexError:
            raise ValidationError("Invalid email address")

        # Check if domain is in allowed list
        if domain not in [d.lower() for d in allowed_domains]:
            raise ValidationError(
                "Access denied. Your email domain is not authorized for this system."
            )

        return email


class RestrictEmailSocialAdapter(DefaultSocialAccountAdapter):
    """
    Restricts social account registration and login to specific email domains.
    """

    def validate_email_domain(self, email):
        """
        Helper method to validate email domain against allowed list.
        Returns True if allowed, False otherwise.
        """
        # Get allowed domains from settings
        allowed_domains = getattr(settings, 'ALLOWED_EMAIL_DOMAINS', [])

        if not allowed_domains:
            # If no domains configured, allow all
            return True

        if not email:
            return False

        # Extract domain from email
        try:
            domain = email.split('@')[1].lower()
        except (IndexError, AttributeError):
            return False

        # Check if domain is in allowed list
        return domain in [d.lower() for d in allowed_domains]

    def pre_social_login(self, request, sociallogin):
        """
        Called BEFORE login for both new and existing users.
        Validates email domain for ALL login attempts.
        """
        # Get email from social account
        email = sociallogin.account.extra_data.get('email')
        if not email:
            # Try to get from email addresses
            email_addresses = sociallogin.email_addresses
            if email_addresses:
                email = email_addresses[0].email

        # Validate domain - block ALL logins from unauthorized domains
        if not self.validate_email_domain(email):
            from django.contrib import messages
            messages.error(request, "Access denied. Your email domain is not authorized for this system.")
            from django.shortcuts import redirect
            raise ImmediateHttpResponse(redirect('/login/'))

    def is_auto_signup_allowed(self, request, sociallogin):
        """
        Controls whether new social signups are allowed.
        """
        email = sociallogin.account.extra_data.get('email')
        return self.validate_email_domain(email)
