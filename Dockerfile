# syntax=docker/dockerfile:1
# check=error=true

# This Dockerfile is designed for production, not development. Use with Kamal or build'n'run by hand:
# docker build -t dummy .
# docker run -d -p 80:80 -e RAILS_MASTER_KEY=<value from config/master.key> --name dummy dummy

# For a containerized dev environment, see Dev Containers: https://guides.rubyonrails.org/getting_started_with_devcontainer.html

# Literal tags so Dependabot can bump them; spec/config/runtime_versions_spec.rb keeps
# .ruby-version and .nvmrc in sync with them.
FROM docker.io/library/node:24.24.0-trixie-slim AS node

FROM docker.io/library/ruby:4.0.10-slim-trixie AS base

# Rails app lives here
WORKDIR /app

ENV BUNDLE_PATH="/usr/local/bundle"

# Install packages needed to run the app. These live in `base` so both the
# `common-build`/`dev` and the slim `prod` runtime stages inherit them.
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y libyaml-dev libjemalloc2 && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Set up jemalloc for better memory management (runtime concern, so it lives in base)
RUN ln -s /usr/lib/*-linux-gnu/libjemalloc.so.2 /usr/lib/libjemalloc.so.2
ENV LD_PRELOAD=/usr/lib/libjemalloc.so.2
ENV MALLOC_CONF="dirty_decay_ms:1000,narenas:2,background_thread:true"

# The development stage is used to run the app locally as serves as the base for building the version
# that will contain the data for prod.
FROM base AS common-build
# Install base packages
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y curl libvips lsb-release gnupg2 fonts-dejavu-core fonts-noto-cjk && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install Postgres 18, so that schema dumping works
RUN echo "deb http://apt.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" > /etc/apt/sources.list.d/pgdg.list
# Trust the PGDG gpg key
RUN curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc| gpg --dearmor -o /etc/apt/trusted.gpg.d/postgresql.gpg
# Install packages needed to build gems
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y build-essential git pkg-config libpq-dev postgresql-client-18 && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY .ruby-version Gemfile Gemfile.lock ./

# Install npm packages
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY --from=node /usr/local/bin/node /usr/local/bin/
COPY --from=node /usr/local/include/node /usr/local/include/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm && \
  node -v

RUN npm install --global --allow-scripts=pnpm "$(node -p 'require("./package.json").packageManager')"
RUN pnpm install --frozen-lockfile

FROM common-build AS dev

# Run bundle install with all packages
RUN bundle install && \
  rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
  bundle exec bootsnap precompile --gemfile

EXPOSE 80

# Entrypoint script always runs, even if command is overwritten
ENTRYPOINT ["/app/config/docker/dev-entrypoint.sh"]

# CMD script doesn't run if command is overwritten (e.g. for migrations)
CMD ["bundle exec puma"]

FROM common-build AS prod-build

# Bundle but without dev and test groups. Gemfile/Gemfile.lock are already present
# from common-build, so installing gems BEFORE copying the app keeps this layer cached
# across deploys that don't touch the Gemfile.
ENV RAILS_ENV="production" \
  BUNDLE_DEPLOYMENT="1" \
  BUNDLE_WITHOUT="development:test"

RUN rm -rf "${BUNDLE_PATH}" && \
  bundle install && \
  rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
  bundle exec bootsnap precompile --gemfile

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times
RUN bundle exec bootsnap precompile app/ lib/

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
ARG HONEYBADGER_REVISION
ARG HONEYBADGER_ASSETS_URL

RUN --mount=type=secret,id=HONEYBADGER_API_KEY,required=false \
  SECRET_KEY_BASE_DUMMY=1 PRECOMPILING_ASSETS=true HONEYBADGER_REPORT_DATA=false \
  HONEYBADGER_API_KEY="$(cat /run/secrets/HONEYBADGER_API_KEY 2>/dev/null)" \
  HONEYBADGER_REVISION=$HONEYBADGER_REVISION \
  HONEYBADGER_ASSETS_URL=$HONEYBADGER_ASSETS_URL \
  ./bin/rails assets:precompile

# Final stage for app image
FROM base AS prod

# Install packages needed to run the app. libvips (with librsvg) and fonts render the Year in
# Review images from SVG to PNG; Noto Sans CJK draws the Japanese, Chinese and Korean in ink names.
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y libpq5 curl libvips42t64 fonts-dejavu-core fonts-noto-cjk && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Copy built artifacts: gems, application
COPY --from=prod-build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=prod-build /app /app

RUN rm -rf /app/tmp/cache /app/tmp/pids /app/tmp/sockets /app/log
RUN mkdir /app/tmp/pids

EXPOSE 3000

# Entrypoint script always runs, even if command is overwritten
ENTRYPOINT ["/app/config/docker/entrypoint.sh"]

# CMD script doesn't run if command is overwritten (e.g. for migrations)
CMD ["bundle exec puma"]
