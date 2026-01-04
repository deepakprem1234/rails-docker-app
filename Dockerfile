# syntax = docker/dockerfile:1

# Make sure RUBY_VERSION matches the Ruby version in .ruby-version and Gemfile
ARG RUBY_VERSION=3.2.9
FROM registry.docker.com/library/ruby:$RUBY_VERSION-slim as base

# Rails app lives here
WORKDIR /rails

# Set production environment (can be overridden)
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT=""


# Throw-away build stage to reduce size of final image
FROM base as build

# Unset BUNDLE_DEPLOYMENT to allow updating Gemfile.lock during build, but keep BUNDLE_PATH
ENV BUNDLE_DEPLOYMENT="" \
    BUNDLE_PATH="/usr/local/bundle"

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential default-libmysqlclient-dev git libvips libyaml-dev pkg-config

# Install application gems (update lockfile if needed)
COPY Gemfile Gemfile.lock* ./
RUN set -e && \
    if [ -f Gemfile.lock ]; then \
      bundle install || (echo "Lockfile outdated, updating..." && bundle update && bundle install); \
    else \
      bundle install; \
    fi && \
    bundle check && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git

# Copy application code
COPY . .

# Add platform to Gemfile.lock after copying all files (detect platform automatically)
RUN bundle lock --add-platform $(ruby -e "puts RUBY_PLATFORM") 2>/dev/null || true

# Precompile bootsnap code for faster boot times (only if bootsnap is available)
RUN bundle exec bootsnap precompile app/ lib/ || true

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile


# Final stage for app image
FROM base

# Install packages needed for deployment
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl default-mysql-client libvips && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Copy built artifacts: gems, application
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /rails /rails

# Run and own only the runtime files as a non-root user for security
RUN useradd rails --create-home --shell /bin/bash && \
    chown -R rails:rails db log storage tmp
USER rails:rails

# Entrypoint prepares the database.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Start the server by default, this can be overwritten at runtime
EXPOSE 3000
CMD ["./bin/rails", "server"]
