#!/usr/bin/env python3
"""Write a FusionAuth kickstart for a self-hosted MacroHard instance.

Secrets come from the environment. Nothing in this file is a live credential.
Browser-facing OAuth/password login redirects require FusionAuth to be
reachable at a public origin set as `FUSIONAUTH_PUBLIC_URL` on
`authentication-service` (while server-to-server calls keep using private
`FUSIONAUTH_BASE_URL=http://fusionauth.railway.internal:9011`).
"""

import json
import os
import pathlib

ROOT = pathlib.Path("/usr/local/fusionauth/kickstart")
LAMBDA = pathlib.Path("/opt/macrohard/populate_jwt_local.js").read_text()

APP_ID = os.environ.get("FUSIONAUTH_CLIENT_ID", "22222222-2222-4222-8222-222222222222")
TENANT_ID = os.environ.get("FUSIONAUTH_TENANT_ID", "11111111-1111-4111-8111-111111111111")
KEY_ID = os.environ.get("FUSIONAUTH_JWT_KEY_ID", "d7d09513-a3f5-401c-9685-34ab6c552453")
LAMBDA_ID = "a7f3e8d2-4b91-4c5a-9e6f-1a2b3c4d5e6f"
TEMPLATE_ID = "33333333-3333-4333-8333-333333333333"
API_KEY = os.environ["FUSIONAUTH_API_KEY"]
JWT_SECRET = os.environ["JWT_SECRET_KEY"]
CLIENT_SECRET = os.environ["FUSIONAUTH_CLIENT_SECRET"]
INTERNAL_KEY = os.environ["INTERNAL_API_SECRET_KEY"]
ISSUER = os.environ.get("ISSUER", "macrohard.local")
PUBLIC_ORIGIN = os.environ["FRONTEND_ORIGIN"].rstrip("/")
SMTP_HOST = os.environ.get("SMTP_HOST", "mailpit.railway.internal")
SMTP_PORT = int(os.environ.get("SMTP_PORT", "1025"))
SMTP_SECURITY = os.environ.get("SMTP_SECURITY", "NONE")
MAIL_FROM = os.environ.get("MAIL_FROM", "noreply@macrohard.local")
AUTH_WEBHOOK = os.environ.get(
    "AUTH_WEBHOOK_BASE", "http://authentication-service.railway.internal:8080"
).rstrip("/")
ADMIN_EMAIL = os.environ.get("FUSIONAUTH_ADMIN_EMAIL", "admin@macrohard.local")
ADMIN_PASSWORD = os.environ["FUSIONAUTH_ADMIN_PASSWORD"]

redirects = [
    f"{PUBLIC_ORIGIN}/app",
    f"{PUBLIC_ORIGIN}/app/",
    f"{PUBLIC_ORIGIN}/auth/oauth/redirect",
    f"{AUTH_WEBHOOK}/oauth/redirect",
]

doc = {
    "apiKeys": [{"key": API_KEY, "description": "MacroHard self-host API key"}],
    "variables": {"defaultTenantId": TENANT_ID},
    "requests": [
        {
            "method": "POST",
            "url": f"/api/key/import/{KEY_ID}",
            "body": {
                "key": {
                    "id": KEY_ID,
                    "algorithm": "HS256",
                    "name": "MacroHard JWT signing key",
                    "secret": JWT_SECRET,
                    "type": "HMAC",
                }
            },
        },
        {
            "method": "POST",
            "url": f"/api/lambda/{LAMBDA_ID}",
            "body": {
                "lambda": {
                    "id": LAMBDA_ID,
                    "name": "Populate JWT (self-host)",
                    "type": "JWTPopulate",
                    "enabled": True,
                    "body": LAMBDA,
                }
            },
        },
        {
            "method": "POST",
            "url": f"/api/email/template/{TEMPLATE_ID}",
            "body": {
                "emailTemplate": {
                    "name": "Passwordless Login",
                    "defaultSubject": "Your MacroHard login code",
                    "defaultHtmlTemplate": "<p>Your MacroHard login code:</p><h1>${code}</h1>",
                    "defaultTextTemplate": "Your MacroHard login code: ${code}",
                    "fromEmail": MAIL_FROM,
                }
            },
        },
        {
            "method": "PATCH",
            "url": f"/api/tenant/{TENANT_ID}",
            "body": {
                "tenant": {
                    "name": "MacroHard",
                    "issuer": ISSUER,
                    "eventConfiguration": {
                        "events": {
                            "user.create": {
                                "enabled": True,
                                "transactionType": "AbsoluteMajority",
                            },
                            "user.create.complete": {
                                "enabled": True,
                                "transactionType": "None",
                            },
                            "user.delete.complete": {
                                "enabled": True,
                                "transactionType": "None",
                            },
                            "user.email.verified": {
                                "enabled": True,
                                "transactionType": "AbsoluteMajority",
                            },
                        }
                    },
                    "jwtConfiguration": {
                        "accessTokenKeyId": KEY_ID,
                        "idTokenKeyId": KEY_ID,
                        "refreshTokenTimeToLiveInMinutes": 43200,
                        "timeToLiveInSeconds": 3600,
                    },
                    "emailConfiguration": {
                        "host": SMTP_HOST,
                        "port": SMTP_PORT,
                        "security": SMTP_SECURITY,
                        "defaultFromEmail": MAIL_FROM,
                        "defaultFromName": "MacroHard",
                        "passwordlessEmailTemplateId": TEMPLATE_ID,
                    },
                    "externalIdentifierConfiguration": {
                        "passwordlessLoginGenerator": {
                            "length": 6,
                            "type": "randomDigits",
                        }
                    },
                }
            },
        },
        {
            "method": "POST",
            "url": f"/api/application/{APP_ID}",
            "tenantId": TENANT_ID,
            "body": {
                "application": {
                    "name": "MacroHard",
                    "tenantId": TENANT_ID,
                    "loginConfiguration": {
                        "allowTokenRefresh": True,
                        "requireAuthentication": True,
                        "generateRefreshTokens": True,
                    },
                    "oauthConfiguration": {
                        "clientId": APP_ID,
                        "clientSecret": CLIENT_SECRET,
                        "enabledGrants": ["authorization_code", "refresh_token"],
                        "authorizedRedirectURLs": redirects,
                        "authorizedURLValidationPolicy": "AllowWildcards",
                        "logoutBehavior": "AllApplications",
                        "logoutURL": f"{PUBLIC_ORIGIN}/app/login",
                        "generateRefreshTokens": True,
                        "requireClientAuthentication": False,
                    },
                    "jwtConfiguration": {
                        "enabled": True,
                        "accessTokenKeyId": KEY_ID,
                        "idTokenKeyId": KEY_ID,
                        "timeToLiveInSeconds": 3600,
                        "refreshTokenTimeToLiveInMinutes": 43200,
                        "refreshTokenExpirationPolicy": "SlidingWindow",
                    },
                    "lambdaConfiguration": {"accessTokenPopulateId": LAMBDA_ID},
                    "passwordlessConfiguration": {"enabled": True},
                }
            },
        },
        {
            "method": "POST",
            "url": "/api/user/registration",
            "body": {
                "user": {"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD},
                "registration": {
                    "applicationId": "3c219e58-ed0e-4b18-ad48-f4f92793ae32",
                    "roles": ["admin"],
                },
            },
        },
        {
            "method": "POST",
            "url": "/api/webhook",
            "body": {
                "webhook": {
                    "description": "Create User Webhook",
                    "connectTimeout": 5000,
                    "readTimeout": 15000,
                    "url": f"{AUTH_WEBHOOK}/webhooks/user",
                    "global": True,
                    "eventsEnabled": {
                        "user.create": True,
                        "user.create.complete": True,
                        "user.email.verified": True,
                    },
                    "headers": {"x-internal-auth-key": INTERNAL_KEY},
                }
            },
        },
        {
            "method": "POST",
            "url": "/api/webhook",
            "body": {
                "webhook": {
                    "description": "Delete User Webhook",
                    "connectTimeout": 5000,
                    "readTimeout": 30000,
                    "url": f"{AUTH_WEBHOOK}/webhooks/user/delete",
                    "global": True,
                    "eventsEnabled": {"user.delete.complete": True},
                    "headers": {"x-internal-auth-key": INTERNAL_KEY},
                }
            },
        },
    ],
}

ROOT.mkdir(parents=True, exist_ok=True)
(ROOT / "kickstart.json").write_text(json.dumps(doc))
