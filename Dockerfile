# newton/Dockerfile
FROM debian:bookworm-slim

# Avoid interactive prompts during installation
ENV DEBIAN_FRONTEND=noninteractive

# Install Postfix and necessary tools
RUN apt-get update && apt-get install -y postfix procps net-tools

#  Create a directory for TLS certificates
RUN mkdir -p /etc/postfix/certs

# Copy the entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh

# Make the script executable
RUN chmod +x /usr/local/bin/entrypoint.sh

# Set the entrypoint to our script
CMD ["/usr/local/bin/entrypoint.sh"]