"""
This file is used to override the `opencve/conf/base.py` settings.
"""

from opencve.conf.base import *  # noqa # pylint: disable=unused-import

DEBUG = False

# Gmail SMTP Configuration for Webserver
EMAIL_BACKEND = "django.core.mail.backends.smtp.EmailBackend"
EMAIL_HOST = "smtp.gmail.com"
EMAIL_HOST_USER = env.str('EMAIL_HOST_USER')
EMAIL_HOST_PASSWORD = env.str('EMAIL_HOST_PASSWORD')
EMAIL_PORT = 587
EMAIL_USE_TLS = True
EMAIL_USE_SSL = False
DEFAULT_FROM_EMAIL = f"OpenCVE <{env.str('EMAIL_HOST_USER')}>"

# Allow access from your domain
ALLOWED_HOSTS = [
    'cve.tumee.com',
    'localhost',
    '127.0.0.1',
    'webserver',  # Container name
]

# CSRF Settings for reverse proxy
CSRF_TRUSTED_ORIGINS = [
    'https://cve.tumee.com',
]

# If behind reverse proxy
USE_X_FORWARDED_HOST = True
SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')

# Add django.contrib.sites and GitHub provider for OAuth
INSTALLED_APPS.extend([
    'django.contrib.sites',
    'allauth.socialaccount.providers.github',
])

# Required for django.contrib.sites
SITE_ID = 1

# Configure static files directory for social auth icons
STATICFILES_DIRS.append(BASE_DIR / 'static')

# Configure the GitHub provider
SOCIALACCOUNT_PROVIDERS = {
    'github': {
        'SCOPE': [
            'user:email',
        ],
        'APPS': [
            {
                'provider_id': 'github',
                'name': 'GitHub',
                'client_id': env.str('GITHUB_CLIENT_ID'),
                'secret': env.str('GITHUB_CLIENT_SECRET'),
            }
        ]
    }
}

# Restrict email domains allowed for registration/login
# Only allow specific domains (e.g., your organization's domains)
ACCOUNT_ADAPTER = 'users.adapters.RestrictEmailAdapter'
SOCIALACCOUNT_ADAPTER = 'users.adapters.RestrictEmailSocialAdapter'
ALLOWED_EMAIL_DOMAINS = ['tumee.com', 'cfbotszone.com', 'cloudflare.com']