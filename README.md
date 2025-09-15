# Postfix Relay Container

This repository contains the configuration for a Postfix-based email relay container. It is designed to act as a simple mail transfer agent (MTA) that forwards emails for a specific domain to an internal mail server.

The system is designed to handle dynamic IP addresses for the internal mail server, automatically updating its own configuration and providing a script to update firewall rules.

## Why?

Running your own email service from home is a pain. ISP's block the ports you need to do it, and even if they don't you'll get sent directly to spam because you don't have a rDNS record or a static IP. I didn't want to pay for an email service and get limited storage either. So, I thought, what if I used a cheap VPS with a static IP and rDNS to serve as a relay for my emails? So I made this docker container to do just that, and it seems to work pretty well!

## Configuration

The container is configured using environment variables.

| Variable                          | Description                                                                               | Default Value |
| --------------------------------- | ----------------------------------------------------------------------------------------- | ------------- |
| `MYHOSTNAME`                      | The fully qualified domain name of the relay server.                                      | (required)    |
| `MYDOMAIN`                        | The domain name of the relay server.                                                      | (required)    |
| `RELAY_FOR_DOMAIN`                | The domain for which this server will relay emails.                                       | (required)    |
| `RELAY_CLIENT`                    | The hostname or IP address of the internal mail server to which emails will be forwarded. | (required)    |
| `RELAY_CLIENT_PORT`               | The port on the internal mail server to connect to.                                       | `25`          |
| `RELAY_CLIENT_TLS_SECURITY_LEVEL` | The TLS security level to use when connecting to the internal mail server.                | `none`        |
| `INTERNAL_SUBMISSION_PORT`        | An optional port to listen on for internal submissions, restricted to `mynetworks`.       | (none)        |
| `ENABLE_SUBMISSIONS`              | Enable SMTPS on port 465 for client submissions. Requires TLS certs.                      | `false`       |
| `ENABLE_SUBMISSION`               | Enable STARTTLS on port 587 for client submissions. Requires TLS certs.                   | `false`       |
| `TLS_CERT_FILE`                   | Path to the TLS certificate file.                                                         | (none)        |
| `TLS_KEY_FILE`                    | Path to the TLS key file.                                                                 | (none)        |
| `POSTFIX_DEBUG_PEER`              | An optional client IP or hostname to enable verbose debug logging for.                    | (none)        |

## Example Docker Compose

```yml
services:
  postfix-relay:
    image: docker.jlwoolf.com/postfix-relay:latest
    container_name: postfix-relay
    ports:
      - "25:25" # Expose Postfix on port 2525 on the host
      - "465:465"
      - "587:587"
      - "2525:2525"
    environment:
      - MYHOSTNAME=relay.example.com # This should resolve to your VPS
      - MYDOMAIN=example.com # this is what your emails use, like "someone@example.com"
      - RELAY_FOR_DOMAIN=example.com
      - RELAY_CLIENT=example.com
      - RELAY_CLIENT_PORT=2525
      - INTERNAL_SUBMISSION_PORT=2525
      - RELAY_CLIENT_TLS_SECURITY_LEVEL=encrypt

      - ENABLE_SUBMISSIONS=true
      - ENABLE_SUBMISSION=true

      - TLS_CERT_FILE=/etc/postfix/certs/cert.pem
      - TLS_KEY_FILE=/etc/postfix/certs/key.pem
    volumes:
      - ./certs:/etc/postfix/certs:ro
```

## How to Run

The recommended way to run this container is using `docker compose`.

1.  Create a `certs` directory and place your TLS certificate (`cert.pem`) and private key (`key.pem`) in it if you are enabling SMTPS/Submission.
2.  Customize the environment variables in `docker-compose.yml` to match your setup.
3.  Run the container:

    ```bash
    docker compose up -d
    ```

## Dynamic IP Handling

### Container

The container's entrypoint script is designed to handle a dynamic IP address for the `RELAY_CLIENT`. On startup, it resolves the IP address and configures Postfix. It then enters a loop, checking for IP address changes every 60 seconds. If the IP changes, it automatically updates the Postfix configuration and reloads the service.

### Firewall Rules (`update-ufw.sh`)

A separate script, `update-ufw.sh`, is provided to manage firewall rules on the host machine. This is useful if the machine running the container is also acting as a firewall.

**Usage**

The script is designed to allow traffic from the `RELAY_CLIENT`'s dynamic IP address to port `2525`.

1.  **Make the script executable:**
    If you haven't already, make the script executable:

    ```bash
    chmod +x update-ufw.sh
    ```

2.  **Set the `RELAY_CLIENT` environment variable:**
    The script requires the `RELAY_CLIENT` environment variable to be set to the hostname of your internal mail server.

3.  **Run the script with `sudo`:**
    The script modifies `ufw` rules and therefore requires root privileges.

    ```bash
    export RELAY_CLIENT=your-internal-mail-server.example.com
    sudo ./update-ufw.sh
    ```

The script will then run, check for IP changes every 60 seconds, and update the `ufw` rules accordingly by deleting the old rule and adding a new one.

