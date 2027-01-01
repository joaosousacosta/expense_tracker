# Expense Tracker

A personal finance app built with Rails 8.1: record income and expenses, set monthly budgets, import bank statements, keep receipts and see where the money goes. Every account is private and protected by mandatory two-factor authentication.

It is a portfolio project. It runs locally and is not deployed anywhere.

![A short tour: a quick entry updates the charts and budgets, a bank statement is imported with rules that choose the categories, and the insights page compares the month with the ones before](docs/images/tour.gif)

| Spending insights | Reviewing a bank statement |
|---|---|
| ![A month compared with the average of the months before](docs/images/insights.png) | ![Rows of a statement with their category and status](docs/images/import-preview.png) |

*The data in the tour and the screenshots is invented.*

**Contents:** [Features](#features) · [Getting started](#getting-started) · [Tests](#tests) · [Architecture](#architecture) · [Security](#security) · [Known limitations](#known-limitations) · [License](#license)

## Features

- **Entries:** income and expenses by category, filtered by month, edited in place and exported to CSV.
- **Dashboard:** expenses by category, in the colour chosen for each, and by day, with a quick entry dialog that updates the page without a reload.
- **Category colours:** every category gets one of twelve suggested colours, and any other can be chosen. The form warns when a colour is already used or hard to see, but accepts it.
- **Budgets:** a monthly limit per category, green below 80%, amber from 80% and red from 100%.
- **Recurring entries:** rent, salary or subscriptions posted every month or year by a background job, with pause and resume.
- **Savings goals:** deposits and withdrawals, a projected date from the recent pace, and the monthly amount a target date needs.
- **Bank statement import:** CSV upload, column mapping, categorization rules, a preview of every row and duplicate detection. [How it works](docs/importing-statements.md)
- **Receipts:** a photo or PDF per entry, only ever served to its owner. [How it works](docs/receipts.md)
- **Spending insights:** a month against the average of the three before, unusual expenses and an end of month estimate. [How it works](docs/spending-insights.md)
- **Hints:** an (i) next to the titles of the main pages says what can be done there.
- **Accounts:** sign up, password reset, two-factor authentication with recovery codes and a replaceable authenticator app, and sessions that expire.

## Getting started

### With Ruby

You need Ruby 3.3.14 and libvips 8.13 or later (`apt install libvips` or `brew install vips`). Without libvips the app still runs, but receipts can only be PDFs and some tests fail.

```bash
git clone https://github.com/joaosousacosta/expense_tracker.git
cd expense_tracker
bin/setup --skip-server        # gems and database
bin/rails tailwindcss:build
bin/dev
```

### With Docker

No Ruby needed. From the cloned folder:

```bash
docker run --rm -it --name expense_tracker -p 127.0.0.1:3000:3000 -e BINDING=0.0.0.0 -v "${PWD}:/app" -w /app ruby:3.3.14 bash -c "apt-get update && apt-get install -y --no-install-recommends libvips && bin/setup --skip-server && bin/rails tailwindcss:build && bin/dev"
```

The app only answers on your own machine, because the development inbox has no sign in. The line works in bash, zsh and PowerShell. In Git Bash, put `MSYS_NO_PATHCONV=1` before it. The gems live in the container, so they are installed again each time it is created.

### Creating an account

Open `http://localhost:3000` and create an account; the email address doesn't have to exist. Then set up two-factor authentication: scan the QR code with any authenticator app and keep the recovery codes.

A new account is empty. To see it with data:

1. Under Categories, create at least one for expenses and one for income.
2. Under Import, upload the invented [`docs/sample-statement.csv`](docs/sample-statement.csv), check the columns and give the rows a category.
3. Add the entries and choose March 2026 on the dashboard, because that is when they are from.

Good to know:

- Emails (password resets and sign-in links) are not sent in development. Read them at `http://localhost:3000/letter_opener`.
- No API keys or secret files are needed. Rails creates a random secret in `tmp/local_secret.txt`, and the encryption keys derive from it. If you delete that file, the stored two-factor secrets can't be read any more: `bin/rails db:reset` starts over with a new database.
- A database created before the app had user accounts can't be migrated if it already has categories. It needs `bin/rails db:reset` too.

## Tests

```bash
bin/rails test           # models, controllers, integration and jobs
bin/rails test:system    # in a real browser: needs Chrome or Chromium
```

With the Docker command above running, use `docker exec expense_tracker bin/rails test` from another terminal. The system tests don't run in that container: it has no browser, and Chrome's sandbox doesn't start as root.

`bin/ci` runs the setup (which clears the local logs), RuboCop, bundler-audit, importmap audit, Brakeman and the unit tests in one go. GitHub Actions runs the same checks and tests, plus the system tests, on every pull request and on every push to `main`.

The app was developed test first. For the main security features, the protections were also removed on purpose to confirm that a test fails without them.

## Architecture

A conventional server-rendered Rails monolith. Pages are ERB, Hotwire adds the parts that update in place, and there is no JavaScript build step.

| Part | Choice |
|---|---|
| Language and framework | Ruby 3.3.14, Rails 8.1 |
| Database | SQLite, with a second SQLite database for the job queue |
| Background jobs | Solid Queue, running inside Puma in development |
| Frontend | Turbo, Stimulus, Tailwind CSS v4, Chartkick and Chart.js through importmap |
| Files | Active Storage on the local disk, libvips for images |
| Authentication | Rails 8's generated authentication, extended with TOTP (`rotp`, `rqrcode`) |
| Tests | Minitest, fixtures, Capybara with headless Chrome |

### Where things are

- `app/models/`: the Active Record models, plus plain Ruby objects for most of what calculates or parses:
  - `Dashboard`, `SpendingInsights` and `SavingsProjection` produce the numbers a page shows.
  - `Statement::*` turns a bank's file into rows, dates and amounts. It never touches the database.
  - `Import::Preview` works out what each row would become, and `Import::Confirmation` writes the entries.
  - `Entry::Receipt` checks an uploaded file, and `Entry::Receipt::Image` re-encodes it.
- `app/controllers/`: thin controllers. Shared steps are concerns, such as `Authentication`, `PendingTwoFactor` and `ImportReview`.
- `app/jobs/`: two jobs, scheduled in `config/recurring.yml`.
- `app/javascript/controllers/`: ten small Stimulus controllers, for dialogs, the menu, hints, chart cleanup, delete confirmations, password hints, category colours, the month picker, selects that submit themselves and forms that must be sent once.
- `app/views/shared/_navbar.html.erb`: the navigation, a full bar from 1280 px and a menu below. The menu is a native `popover`, so the browser handles Esc and the open state, and it opens without JavaScript.
- `app/views/shared/_hint*.html.erb`: the hints. The (i) is a native `<details>`, which announces whether it is open and works without JavaScript. The text sits outside it, to take the page's whole width, so CSS shows it with `:has()`.
- `public/*.html`: the error pages, with their own copy of the styles and nothing else to load but the icon, so they show even when the database is down. In production Rails serves them. In development the last route in `config/routes.rb` does the same for addresses that don't exist, while errors such as a missing record or a crash keep Rails' own screen.
- `app/assets/tailwind/application.css`: every colour, named by what it is for: `surface`, `primary` and `ink`, plus `good`, `warning` and `danger` for states. The suggested category colours are in `Category::Color`, and the chart by day has its own in `DashboardHelper`. Text has a contrast of at least 4.5:1, and a state is never shown by colour alone.

### Data model

```mermaid
erDiagram
    User ||--o{ Session : "signs in with"
    User ||--o{ RecoveryCode : has
    User ||--o{ Category : owns
    User ||--o{ SavingsGoal : owns
    User ||--o{ CategorizationRule : owns
    User ||--o{ Import : uploads
    Category ||--o{ Entry : groups
    Category ||--o{ RecurringEntry : groups
    Category ||--o{ CategorizationRule : "assigned by"
    RecurringEntry |o--o{ Entry : posts
    SavingsGoal ||--o{ SavingsContribution : receives
    Import ||--o{ ImportRow : contains
    Category |o--o{ ImportRow : "chosen for"
```

- A category is either income or expense, and an entry takes its kind from its category. An entry's amount is always positive.
- Entries belong to a user through their category, so there is one owner to check and no second column that could disagree.
- An entry's receipt is an Active Storage attachment, left out of the diagram.
- Deleting a category deletes its entries. Deleting a recurring entry keeps what it already posted.

### A request, from start to end

1. `Authentication` finds the session from a signed cookie. It rejects expired sessions and those of users without two-factor authentication.
2. The controller looks records up through `Current.user` (`Current.user.entries.find(id)`), never through the model alone. Someone else's id is a 404, the same as one that doesn't exist.
3. When a form sends a `category_id`, it is looked up in the user's own categories. Another user's id becomes no category, and validation fails; in the import it is a 404.
4. The page is rendered on the server.

The two scheduled jobs are the exception to rule 2, because they work for every user: one posts recurring entries to their own category, and the other deletes old statements.

### Updating in place

- **Entry list:** each row is a Turbo Frame, so editing, cancelling and deleting replace that row only. The "No entries found" message is always in the page and CSS shows it when no rows are left, so deleting doesn't need to know which month is on screen. Editing does: its links and form carry the month, and an entry whose new date is outside it leaves the list, with a message that links to its new month. A row that stays keeps its place, so the order by date is only right again after a reload. The same URLs still work as full pages.
- **Quick entry:** it answers with Turbo Streams that replace the charts, budgets, form and message. It has its own `QuickEntriesController` because Turbo accepts streams on every form submission: if `EntriesController#create` could answer with one, the normal form would stop redirecting.
- **Going back:** Turbo shows a page it kept from before, and forgets those pages after a form answered with HTML, but not after a stream. Every stream that changes entries starts with a `clear_cache` action of our own (`application.js`), so Back asks the server again and doesn't show old totals or rows. Messages about what was just done carry `data-turbo-temporary`, so the kept page doesn't repeat them. The browser has a cache of its own, which is told not to keep any page: going back after signing out leads to the sign in page.
- **Screen readers:** a status message is only announced when it changes something inside a region the screen reader already knows. `shared/_flash` keeps an empty `#flash` with `role="status"` on the page, so messages that arrive without a new page (a quick entry, a change that refreshes the import preview in place) land inside it. Alerts, and the list of errors above a refused form, have `role="alert"`, which is announced when it is added to the page, and stay outside that region, so nothing is announced twice.
- **Deleting:** one shared `<dialog>` replaces the browser's confirmation. Its text contains names typed by users, so it is set as text, never as HTML.

### Recurring entries

An hourly job posts everything that is due, catching up on days when the app was off. It runs hourly rather than daily because Solid Queue doesn't replay a run it missed, and an extra run finds nothing to do.

- A lock and a unique index on the recurring entry and its date prevent posting twice.
- Dates always count from the start date, so an entry on the 31st falls on 28 February and returns to 31 March.
- Editing a recurring entry first posts what was already due on the old terms.

### Amounts and dates

- Every amount field accepts `12.50` and `12,50`. `1,000` is rejected, because the comma could be a decimal or a thousands separator.
- More than two decimals (`12.345`, `0.001`) are refused, not rounded, so what is saved is what was typed. An amount saved before this rule doesn't stop the rest of its record from being edited.
- SQLite doesn't enforce a column's precision, so every amount has an upper limit in the model.
- Entries and the start of recurring entries take dates from 1970 to the end of next year, the same as imported statements, so a year typed as `0026` is refused. Deposits and withdrawals can't be dated before 1970 or in the future, and a goal's target date can be up to 100 years away. A target date that doesn't exist, such as 30 February, is refused instead of being read as blank, which would clear the saved one. As with amounts, a date saved before this rule can stay as it is.
- CSV exports put a `'` before descriptions and category names that start with a character a spreadsheet would run as a formula.

## Security

### Signing in

```mermaid
flowchart TD
    A[Email and password] --> B{"10 failures for this account<br/>in 15 minutes?"}
    B -- No --> C{Correct?}
    C -- No --> D[Counts as a failure]
    C -- Yes --> F{Two-factor set up?}
    B -- Yes --> E["Same message either way.<br/>If correct, a one-time link is emailed"]
    E -- link opened and confirmed --> F
    F -- Yes --> G[Code or recovery code]
    F -- No --> H[Scan the QR code and enter a code]
    G --> I[Session starts]
    H --> I
```

Until the code is right there is no session, only a pending state that lasts five minutes.

### Replacing the authenticator app

For a new phone, or a lost one. It starts on the Security page, signed in:

1. Confirm the password and a code: from the old app, or an unused recovery code. The session gets a new cookie, so a stolen copy of the old one never sees the next step.
2. Scan a new QR code. The old app still works, and leaving here changes nothing except that a recovery code used in step 1 is spent.
3. Enter a code from the new app within ten minutes. Only now does the old app stop working. The recovery codes are replaced, every other session ends and the owner gets an email.

Until step 3 the new secret is only in the encrypted session cookie. It is tied to that session, the password and the app being replaced, so an old cookie can't bring it back later.

### Protections

- **Passwords:** hashed with bcrypt. The rules follow NIST SP 800-63B: at least 12 characters, no composition rules, and a check against 10,000 common passwords, including variations such as `Password1234!`.
- **Two-factor authentication:** TOTP, required for everyone. A code works once. The secret is encrypted in the database. There are ten recovery codes, shown once and stored as hashes.
- **Rate limits:** by IP address on signing in, signing up, two-factor codes and asking for a reset email. By account on two-factor codes at sign in, on replacing the authenticator app and on generating recovery codes (10 in 15 minutes and 50 a day, counted apart), and on reset emails (5 in 15 minutes).
- **Sessions:** they end after 7 days without use or 30 days in total. A password reset ends all of them and any sign in left halfway, and replacing the authenticator app ends all but the current one, which gets a new cookie. The cookie is signed, `HttpOnly` and `SameSite=Lax`, and `Secure` in production.
- **Content Security Policy:** scripts only run from the app itself or with a nonce that changes on sign in and sign out. Nothing loads from another site.
- **Uploads:** statements and receipts are limited in size and checked by content. Images are re-encoded, which removes their location and other metadata.
- **Logs:** amounts, descriptions, names, rule patterns, email addresses, secrets and the tokens of emailed links are filtered from the URLs, the parameters and the SQL values. The text of emails is not logged at all.
- **Checks:** Brakeman, bundler-audit and importmap audit run in CI. Gitleaks is run by hand, and its configuration (`.gitleaks.toml`) only allows the test users' password.

### Trade-offs

These were deliberate, and each has a cost.

**Signing in**

- **A link instead of a lockout.** Blocking an account after failed attempts would let anyone lock its owner out. The emailed link keeps the owner in, but depends on their inbox. Requests sent at the same moment can go slightly over the limit of ten.
- **Reset emails do have a hard limit per account.** Otherwise anyone could flood an inbox. The cost is that someone else can use up the limit.
- **The first two-factor setup trusts the password.** Whoever signs in first to an account without it sets it up. Sign up leads straight into the setup, so the gap only exists for accounts that never finished it.
- **Losing the authenticator app and every recovery code locks the account for good.** An emailed way out would make the inbox enough to skip the second factor.
- **Replacing a lost app takes two recovery codes,** one to sign in and another to confirm. Someone who signs in with their last code can't replace the app any more, so signing in with a recovery code shows how many are left.
- **The new key is as safe as the browser during those ten minutes.** Someone who copies its cookies after step 1 could see the key, and even finish the replacement. The rate limits and the email don't prevent that.
- **New recovery codes are tied to the session that made them,** so the next person to use the browser can't see them. If that session ends before the page opens, the codes are lost and have to be generated again. Until the page opens they travel in the encrypted cookie, so whoever copied the browser's cookies at that moment could see them too while the session lasts.
- **Whoever holds a stolen session can use up the daily limit** on generating codes or replacing the app, and the owner has to wait. Signing in has its own count and isn't affected.
- **The email about a replaced app is only a warning.** It can't undo the change. Whoever did it had the password and a code; resetting the password signs them out, but the owner still needs the new app to get back in.
- **Sign up says when an email is already registered,** and doesn't check that the address belongs to whoever signs up. Signing in and asking for a reset show the same message whether or not the account exists.
- **The limit of five wrong codes in a row is a convenience.** It lives in the session cookie, which can be replayed. The limits per account are the real protection.
- **Recovery codes use SHA-256, not bcrypt.** They are random (about 50 bits), so there is no dictionary to try, and a hash can be looked up directly.
- **Few of the common passwords have 12 characters.** The list is useful because the password is also compared without its leading and trailing digits and symbols, and with substitutions such as `0` for `o` undone.

**In the browser**

- **Inline styles are allowed.** The charts, budget bars and category colours need `style-src 'unsafe-inline'`. A category's colour is the only one that people type in, and the server only accepts `#` and six hexadecimal digits. Injected CSS can't run code, and `script-src` stays strict.
- **Forms that start or end a session load the whole page.** The nonce changes at that moment, and Turbo would keep the old one.
- **The browser is told not to keep any page** (`Cache-Control: no-store`). Otherwise the next person to use it could press Back after a sign out and see entries, new recovery codes or the password still typed in the form. It covers the public pages too, because Turbo loads private pages into the document that is already open. The cost is that coming back from another site usually asks the server for the page again; moving inside the app still uses Turbo's own copies, which go away on sign out. Chrome may still keep such a page for up to three minutes, but drops it when the cookies change, as they do on sign out. A session that expires by itself empties neither cache, so Back can still show what was open in that tab. Tried in Chromium only.

**Stored data**

- **Entries and receipts are not encrypted.** Two-factor secrets and pending statements are. Protecting the rest from a stolen disk is left to disk encryption.
- **The encryption keys in development derive from a local secret,** so no key is in the repository. Production reads its own from the credentials and refuses to start without them.
- **Duplicate detection depends on the app's secret.** Imported rows are recognised by an HMAC, which says nothing about their content. If the secret changes, earlier imports are no longer recognised.
- **Insights are not stored.** They are calculated from the user's entries on each request.

**Uploads**

- **The size is checked after the upload arrives.** Rack writes the whole body to disk first, so a deployment needs a limit in front of the app. Thruster has one, `MAX_REQUEST_BODY`, which is off by default.
- **There is no total quota per user,** only limits per file and per 10 minutes.
- **Images can use a lot of memory.** The worst accepted file I tried peaked near 900 MB, so each process re-encodes one upload at a time.
- **PDFs are kept as sent, metadata included.** Cleaning them or making thumbnails would mean parsing untrusted PDFs. A text file that starts like a PDF is accepted, but is only ever served as a PDF.
- **Confirming a statement blocks other writes.** All its rows go in one transaction, and SQLite has a single writer. With 2000 rows it took about 1.6 seconds on my machine; other writes wait up to 5.
- **The limit of three pending statements relies on SQLite,** where Rails starts write transactions with an immediate lock. A row lock covers other databases.

**Logs**

- Dates, income or expense, IP addresses and browser names stay readable, and so does a name typed by hand into a URL such as `?category[name]=`.
- Reset and sign-in links carry their token as a parameter, because Rails doesn't filter the path of a URL. This only cleans the app's own log: a proxy in front of it can still write the whole URL, or the `Referer` header, which repeats it on the requests those pages make. The tokens expire after 15 minutes and work once.
- Action Mailer's log is off, because at debug level it includes the whole email. The cost is that successful deliveries leave no line of their own; the job that sends each email still does.
- Rails logs malformed input as it was sent: JSON at debug level, and a broken query string at any level. A link damaged when copied, with a stray `%` at the end, would show its token.
- The console also hides the filtered fields when it prints a record.

**Dependencies**

- `action_text-trix` comes with Rails, but the app doesn't use Action Text. It is kept up to date because bundler-audit fails CI on any advisory.

### Before deploying it

The production configuration is mostly what Rails generates, and it has never been used. At least this is missing:

- a host name for the links in emails (it is still `example.com`), a sender address and an SMTP server;
- new credentials with the encryption keys: the `config/credentials.yml.enc` in the repository can't be opened without its key, which is not published;
- something to run the background jobs (`SOLID_QUEUE_IN_PUMA` or `bin/jobs`). Without it, emails aren't sent, recurring entries aren't posted on schedule and old statements aren't deleted;
- a decision on the cache, which holds the rate limit counters. Production doesn't set a store, so Rails uses files in `tmp/cache`: they are shared by the processes on one machine, but not between machines, and are lost when a container is replaced. In development the counters are in memory and restart with the server;
- a limit on the size of requests, as explained above;
- a proxy that doesn't log query strings or the `Referer` header, where the tokens of emailed links are. Thruster 0.1.30 logs query strings unless `LOG_REQUESTS` is `false`;
- the allowed host names (`config.hosts`).

Solid Cache, Solid Cable and Kamal are in the `Gemfile` because Rails includes them. They are not set up. Nothing uses Action Cable, whose production configuration still expects a Redis gem that isn't installed.

## Known limitations

- "Today" is in UTC, so around midnight an entry can count for the day before or after. Where the clock is ahead of UTC, a deposit or withdrawal dated today is refused as being in the future until UTC reaches the same day: in mainland Portugal, from midnight to 1 am in summer time.
- Amounts are in euros only.
- Twelve colours can't all be easy to tell apart, above all for colour-blind readers, and nothing can be promised about colours people choose. That is why the chart comes with a list of names and amounts. From the 13th category on, the suggested colours repeat.
- Screen readers may not announce a success message that comes with a new page, or an error on the sign in, sign up, password reset and two-factor pages or after opening a receipt: the message is already there when the page arrives. In the import, repeating the same change or the same mistake in the columns may be silent too, because nothing on the page changes. This was only tried with Windows Narrator: three refused forms in the app itself (a quick entry, an edit in the list and a new category), in Chrome, and the rest on a test page.

## License

[MIT](LICENSE). The password list and the JavaScript libraries in the repository have their own notices, in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
