#!/usr/bin/env python3
"""Lets Trekk send email: codes for new accounts and password resets. Run once, in the Terminal app, by the project's owner.

Needs a Gmail address used only for Trekk, an app password for it (myaccount.google.com/apppasswords, after switching on
2-Step Verification) and a Supabase access token (supabase.com/dashboard/account/tokens). They are typed hidden, go only
to Google and Supabase, and are not stored on this Mac. Delete the token afterwards.
"""
import getpass, json, smtplib, sys, urllib.error, urllib.request

API = "https://api.supabase.com/v1/projects/rnfbwkezotwdwdqletms/"


def mail(text, extra=""):
    return (f'<p>{text}</p><p style="font-size:28px;letter-spacing:4px"><b>{{{{ .Token }}}}</b></p>'
            f'<p>It works for 10 minutes. If you didn\'t ask for this, ignore this email.</p>{extra}')


def call(method, path, body, token):
    request = urllib.request.Request(API + path, json.dumps(body).encode(), method=method, headers={
        "Authorization": f"Bearer {token}", "Content-Type": "application/json", "User-Agent": "trekk-setup"})
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            answer.read()
    except urllib.error.HTTPError as error:
        sys.exit(f"Supabase refused ({error.code}): {error.read().decode()[:300]}")


address = input("Gmail address for Trekk: ").strip()
password = getpass.getpass("App password (16 letters): ").replace(" ", "")
token = getpass.getpass("Supabase access token: ").strip()

try:
    with smtplib.SMTP_SSL("smtp.gmail.com", 465, timeout=20) as server:
        server.login(address, password)
except smtplib.SMTPAuthenticationError:
    sys.exit("Gmail refused that address or app password. Nothing was changed.")
except (smtplib.SMTPException, OSError) as error:
    sys.exit(f"Gmail couldn't be reached ({error}). Nothing was changed.")

call("PATCH", "config/auth", {
    "smtp_host": "smtp.gmail.com", "smtp_port": "465", "smtp_user": address, "smtp_pass": password,
    "smtp_admin_email": address, "smtp_sender_name": "Trekk", "smtp_max_frequency": 60, "rate_limit_email_sent": 60,
    "mailer_otp_length": 6, "mailer_otp_exp": 600, "mailer_autoconfirm": False, "mailer_secure_email_change_enabled": True,
    "security_manual_linking_enabled": True,
    "mailer_subjects_confirmation": "Your Trekk code", "mailer_templates_confirmation_content": mail("Your code for Trekk:"),
    "mailer_subjects_magic_link": "Your Trekk code", "mailer_templates_magic_link_content": mail("Your code for Trekk:"),
    "mailer_subjects_email_change": "Confirm your email for Trekk",
    "mailer_templates_email_change_content": mail("Your code to change the email of your Trekk account:"),
    "mailer_subjects_reauthentication": "Your Trekk code", "mailer_templates_reauthentication_content": mail("Your code for Trekk:"),
    "mailer_subjects_recovery": "Reset your Trekk password",
    "mailer_templates_recovery_content": mail(
        "Your code to choose a new Trekk password:",
        '<p>Or open this on the phone where you asked for it: <a href="{{ .ConfirmationURL }}">Choose a new password</a></p>'),
}, token)
# Only now: from here on the apps offer email sign-up, without an update.
call("POST", "database/query", {"query": "update public.login_options set email_codes = true, linking = true"}, token)
print("Done. Close and open Trekk, then try Create Account with an email. You can delete the access token now.")
