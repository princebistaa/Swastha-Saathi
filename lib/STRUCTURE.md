# Project Structure

This project uses a simple feature-first layout:

- `features/` — dashboard grouped by role
- `app/` — app bootstrap, root shell, splash
- `services/` and `utils/` — shared backend/helpers

## Quick navigation

- `screens/auth/login_screen.dart`
- `features/dashboard/admin/admin_dashboard.dart`
- `features/dashboard/doctor/doctor_dashboard.dart`
- `features/dashboard/patient/patient_dashboard.dart`

## Feature folders

- `features/dashboard/admin/` — admin implementation
- `features/dashboard/doctor/` — doctor + prescribe implementation
- `features/dashboard/patient/` — patient home, medicines, calendar, history

## Core app files

- `main.dart` — bootstrap and global app state
- `app/` — app shell, splash, and app-wide behavior
- `services/` — integrations (notifications, backend helpers)
- `utils/` — shared helper functions
