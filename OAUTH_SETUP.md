# OpenCVE OAuth Setup - GitHub Authentication

This document explains the GitHub OAuth configuration for OpenCVE.

## Configuration Files

### 1. Environment Variables (`/root/opencve/web/opencve/conf/.env`)

Add your GitHub OAuth credentials and email settings to the `.env` file:

```bash
# GitHub OAuth Configuration
OPENCVE_GITHUB_CLIENT_ID=YOUR_GITHUB_CLIENT_ID_HERE
OPENCVE_GITHUB_CLIENT_SECRET=YOUR_GITHUB_CLIENT_SECRET_HERE

# Email Configuration
OPENCVE_EMAIL_HOST_USER=your-email@gmail.com
OPENCVE_EMAIL_HOST_PASSWORD=your-gmail-app-password
```

**Important:** Keep the `.env` file secure and never commit it to git. All secrets are now stored in environment variables.

### 2. Django Settings (`/root/opencve/web/opencve/conf/settings.py`)

The following configuration has been added:

```python
# Add django.contrib.sites and GitHub provider for OAuth
INSTALLED_APPS.extend([
    'django.contrib.sites',
    'allauth.socialaccount.providers.github',
])

# Required for django.contrib.sites
SITE_ID = 1

# Configure static files directory for social auth icons
STATICFILES_DIRS.append(BASE_DIR / 'static')

# Configure the GitHub provider (reads from environment variables)
SOCIALACCOUNT_PROVIDERS = {
    'github': {
        'SCOPE': [
            'user',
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
```

### 3. GitHub OAuth App Configuration

**GitHub OAuth App Settings:**
- Client ID: `YOUR_GITHUB_CLIENT_ID_HERE`
- Client Secret: `YOUR_GITHUB_CLIENT_SECRET_HERE`
- Authorization callback URL: `https://cve.tumee.com/settings/github/login/callback/`

Configure at: https://github.com/settings/developers

## Database Setup

The following tables were created for OAuth support:

1. `django_site` - Stores site configuration
2. `socialaccount_socialapp_sites` - Links social apps to sites

These were created manually due to migration dependency issues.

## Static Files - GitHub Icon

**Important:** The GitHub icon must be maintained separately from git updates.

### Icon Location
- **Source:** `/root/opencve/web/static/img/icons/github.png`
- **Served from:** Docker volume `opencve_staticfiles:/static/img/icons/github.png`

### After Git Updates

When you update OpenCVE from git, you must rebuild static files to ensure the icon is available:

```bash
cd /root/opencve/docker
docker exec opencve-webserver-1 python manage.py collectstatic --noinput
```

This copies the icon from the source directory to the Docker volume where nginx serves it.

### If Icon Is Missing

If the GitHub icon disappears after updates:

```bash
# 1. Verify icon exists in source
ls -la /root/opencve/web/static/img/icons/github.png

# 2. If missing, re-download it
mkdir -p /root/opencve/web/static/img/icons
wget -O /root/opencve/web/static/img/icons/github.png \
  "https://github.githubassets.com/assets/GitHub-Mark-ea2971cee799.png"

# 3. Copy to Docker volume (method 1 - via collectstatic)
docker exec opencve-webserver-1 python manage.py collectstatic --noinput

# 4. OR copy directly to volume (method 2 - if collectstatic doesn't work)
docker run --rm \
  -v opencve_staticfiles:/static \
  -v /root/opencve/web/static/img/icons:/source:ro \
  alpine cp /source/github.png /static/img/icons/github.png

# 5. Restart webserver
docker restart opencve-webserver-1
```

## Domain Configuration

The site is configured for:
- Primary domain: `cve.tumee.com`
- CNAME alias: `opencve.cfbotszone.com` (proxied through Cloudflare for SSL)

### Multi-Domain Access

No Traefik configuration changes are needed for the CNAME to work. Cloudflare proxy handles SSL automatically for `opencve.cfbotszone.com`, while Traefik handles SSL for `cve.tumee.com` via DNS challenge.

## Troubleshooting

### "Sign in with" button shows no provider name or broken icon
- Check that the icon exists in the static volume
- Run `collectstatic` and restart the webserver
- Verify STATICFILES_DIRS is configured correctly

### "redirect_uri is not associated with this application"
- Verify callback URL in GitHub OAuth app is: `https://cve.tumee.com/settings/github/login/callback/`
- Note: OpenCVE uses `/settings/github/login/` not the standard `/accounts/github/login/`

### 500 Internal Server Error
- Check logs: `docker logs opencve-webserver-1 --tail 50`
- Common issues:
  - Multiple SocialApp entries in database (delete duplicates)
  - Missing `django_site` table
  - Missing `socialaccount_socialapp_sites` table

## Email Domain Restrictions

To restrict registration and login to specific email domains, a custom adapter has been created.

### Configuration

Edit `/root/opencve/web/opencve/conf/settings.py` and update the allowed domains list:

```python
ALLOWED_EMAIL_DOMAINS = ['tumee.com', 'cfbotszone.com', 'cloudflare.com']
```

### How It Works

- **Regular signups:** The `RestrictEmailAdapter` validates email domains during registration
- **OAuth/Social logins:** The `RestrictEmailSocialAdapter` validates email domains during GitHub login
- Users with email addresses from other domains will see an error message

### Custom Adapter Code

The domain restriction logic is implemented in `/root/opencve/web/users/adapters.py`:
- `RestrictEmailAdapter` - Restricts email signup
- `RestrictEmailSocialAdapter` - Restricts OAuth/social login

## References

- OpenCVE Social Auth Docs: https://docs.opencve.io/guides/social_auth/
- Django Allauth: https://docs.allauth.org/
