# Spec Delta

## MODIFIED Requirements

### Requirement: Admin navigation

Authenticated admin portal pages SHALL render a left sidebar with the portal's navigation: a link to the dashboard, a link to the known hosts page, a "Stream Service" item with "Apps" and "API Keys" sub-items, a "Signaling Service" item with "Apps" and "API Keys" sub-items, the signed-in admin's email, a link to the settings page, and a log out action. The admin navigation bar SHALL show the portal brand and an icon button that collapses/expands the sidebar. The log out action SHALL work without client-side JavaScript (form POST with method override to the DELETE route).

#### Scenario: Navigating via the sidebar

- **WHEN** an authenticated admin is on any portal page
- **THEN** the sidebar shows a link to the dashboard, a link to the known hosts page, a "Stream Service" item with "Apps" and "API Keys" sub-items, a "Signaling Service" item with "Apps" and "API Keys" sub-items, the admin's email, a link to the settings page, and a log out button

#### Scenario: Navigating to settings

- **WHEN** an authenticated admin activates the settings link in the sidebar
- **THEN** they are taken to the settings page

#### Scenario: Navigating to the dashboard

- **WHEN** an authenticated admin activates the dashboard link in the sidebar
- **THEN** they are taken to the admin portal dashboard

#### Scenario: Navigating to stream service apps

- **WHEN** an authenticated admin activates the "Apps" sub-item under "Stream Service" in the sidebar
- **THEN** they are taken to the stream service apps page

#### Scenario: Navigating to stream service API keys

- **WHEN** an authenticated admin activates the "API Keys" sub-item under "Stream Service" in the sidebar
- **THEN** they are taken to the stream service API keys page

#### Scenario: Navigating to signaling service apps

- **WHEN** an authenticated admin activates the "Apps" sub-item under "Signaling Service" in the sidebar
- **THEN** they are taken to the signaling service apps page

#### Scenario: Navigating to signaling service API keys

- **WHEN** an authenticated admin activates the "API Keys" sub-item under "Signaling Service" in the sidebar
- **THEN** they are taken to the signaling service API keys page

#### Scenario: Log out without JavaScript

- **WHEN** an authenticated admin activates the log out button
- **THEN** a form POST is submitted to the log-out endpoint, the session is invalidated, and the admin is redirected to the sign-in page
