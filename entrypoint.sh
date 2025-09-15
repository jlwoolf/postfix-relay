#!/bin/bash

# --- Read Environment Variables ---
: "${MYHOSTNAME?Need to set MYHOSTNAME}"
: "${MYDOMAIN?Need to set MYDOMAIN}"
: "${RELAY_FOR_DOMAIN?Need to set RELAY_FOR_DOMAIN}"
: "${RELAY_CLIENT?Need to set RELAY_CLIENT}"

# Read optional variables with defaults
CLIENT_PORT=${RELAY_CLIENT_PORT:-25}
TLS_LEVEL=${RELAY_CLIENT_TLS_SECURITY_LEVEL:-none}
ENABLE_SUBMISSIONS=${ENABLE_SUBMISSIONS:-false}
ENABLE_SUBMISSION=${ENABLE_SUBMISSION:-false}

echo "🚀 Starting Postfix configuration for MX Gateway..."
echo "----------------------------------------------------"
echo "  My Hostname:         $MYHOSTNAME"
echo "  My Domain:           $MYDOMAIN"
echo "  Relaying for Domain: $RELAY_FOR_DOMAIN"
echo "  Internal Client:     $RELAY_CLIENT"
echo "  Client Port:         $CLIENT_PORT"
echo "  Client TLS Level:    $TLS_LEVEL"
echo "  SMTPS:               $ENABLE_SUBMISSIONS"
echo "  STARTTLS:            $ENABLE_SUBMISSION"
echo "----------------------------------------------------"


postconf -e "maillog_file = /dev/stdout"


# --- Resolve dynamic IP address ---
RELAY_CLIENT_IP=$(getent hosts "$RELAY_CLIENT" | awk '{ print $1 }')
if [ -z "$RELAY_CLIENT_IP" ]; then
    echo "🚨 ERROR: Could not resolve IP for RELAY_CLIENT: $RELAY_CLIENT"
    exit 1
fi
echo "✅ Resolved '$RELAY_CLIENT' to IP: $RELAY_CLIENT_IP."

# --- Configure main.cf ---
postconf -e "myhostname = $MYHOSTNAME"
postconf -e "mydomain = $MYDOMAIN"
postconf -e "mydestination = localhost.localdomain, localhost"
postconf -e "mynetworks = 127.0.0.0/8 [::ffff:127.0.0.0]/104 [::1]/128 $RELAY_CLIENT_IP"

# --- Configure Inbound Mail Routing ---
postconf -e "relay_domains = $RELAY_FOR_DOMAIN"
postconf -e "transport_maps = hash:/etc/postfix/transport"
echo "$RELAY_FOR_DOMAIN smtp:[$RELAY_CLIENT_IP]:$CLIENT_PORT" > /etc/postfix/transport
postmap /etc/postfix/transport
echo "✅ Configured inbound routing to '$RELAY_CLIENT' on port '$CLIENT_PORT'."

if [ -n "$INTERNAL_SUBMISSION_PORT" ]; then
    echo "🚪 Configuring internal submission port on $INTERNAL_SUBMISSION_PORT..."
    
    # Add a new listener service to master.cf for the specified port
    # This service is restricted to only allow clients defined in mynetworks
    postconf -M "$INTERNAL_SUBMISSION_PORT/inet=$INTERNAL_SUBMISSION_PORT     inet  n       -       y       -       -       smtpd \
	  -o smtpd_client_restrictions=permit_mynetworks,reject"
    
    echo "✅ Internal submission service configured successfully."
else
    echo "ℹ️ No internal submission port configured."
fi

# --- Configure Per-Client TLS Policy ---
# Only configure TLS policy if a level other than 'none' is specified.
if [ "$TLS_LEVEL" != "none" ]; then
    postconf -e "smtp_tls_policy_maps = hash:/etc/postfix/tls_policy"
    # Define the policy for the specific destination host and port
    echo "[$RELAY_CLIENT]:$CLIENT_PORT $TLS_LEVEL" > /etc/postfix/tls_policy
    postmap /etc/postfix/tls_policy
    echo "✅ Configured TLS policy for '$RELAY_CLIENT' with level '$TLS_LEVEL'."
else
    echo "ℹ️ No TLS policy configured for internal client."
fi

if [ "$ENABLE_SUBMISSIONS" = "true" ] || [ "$ENABLE_SUBMISSION" = "true" ]; then
	if [ ! -f "$TLS_CERT_FILE" ] || [ ! -f "$TLS_KEY_FILE" ]; then
        echo "🚨 ERROR: SMTPS is enabled, but cert or key file is missing."
        echo "    Cert: $TLS_CERT_FILE"
        echo "    Key:  $TLS_KEY_FILE"
        exit 1
    fi

    # Configure Postfix main.cf for TLS
    postconf -e "smtpd_tls_cert_file = $TLS_CERT_FILE"
    postconf -e "smtpd_tls_key_file = $TLS_KEY_FILE"
    postconf -e "smtpd_tls_security_level = may" # For opportunistic TLS on port 25
    postconf -e "smtp_tls_security_level = may"
	postconf -e "smtp_tls_loglevel = 1"
fi

if [ "$ENABLE_SUBMISSIONS" = "true" ]; then
    echo "🔒 Enabling SMTPS on port 465..."

	# Enable the SMTPS service in master.cf
	postconf -M submissions/inet="submissions     inet  n       -       y       -       -       smtpd \
	  -o syslog_name=postfix/submissions \
	  -o smtpd_tls_wrappermode=yes \
	  -o smtpd_sasl_auth_enable=yes \
	  -o smtpd_reject_unlisted_recipient=no"
    
    echo "✅ SMTPS service configured successfully."
else
    echo "ℹ️ SMTPS is disabled."
fi

# --- Configure Submission Port (587) for STARTTLS ---
if [ "$ENABLE_SUBMISSION" = "true" ]; then
    echo "⚡ Enabling STARTTLS on submission port 587..."

    postconf -M submission/inet="submission inet  n       -       y       -       -       smtpd \
	  -o syslog_name=postfix/submission \
	  -o smtpd_tls_security_level=encrypt \
	  -o smtpd_sasl_auth_enable=yes \
	  -o smtpd_client_restrictions=permit_sasl_authenticated,reject"

    echo "✅ Submission service configured successfully."
else
    echo "ℹ️ Submission port 587 is disabled."
fi

# --- Configure Debug Logging ---
if [ -n "$POSTFIX_DEBUG_PEER" ]; then
    echo "🔬 Enabling verbose debug logging for peer: $POSTFIX_DEBUG_PEER"
    postconf -e "debug_peer_list = $POSTFIX_DEBUG_PEER"
else
    echo "ℹ️ Standard logging level is enabled."
fi

cp /etc/resolv.conf /var/spool/postfix/etc/resolv.conf

# --- Start Postfix ---
echo "📬 Starting Postfix service..."
postfix start

# --- IP Change Monitor ---
echo "🔄 Starting IP change monitor for '$RELAY_CLIENT'..."
CURRENT_IP=$RELAY_CLIENT_IP
while true; do
    sleep 60
    NEW_IP=$(getent hosts "$RELAY_CLIENT" | awk '{ print $1 }')

    if [ -z "$NEW_IP" ]; then
        echo "🚨 WARNING: Could not resolve IP for RELAY_CLIENT: $RELAY_CLIENT. Skipping update."
    elif [ "$NEW_IP" != "$CURRENT_IP" ]; then
        echo "🔄 IP for '$RELAY_CLIENT' has changed from '$CURRENT_IP' to '$NEW_IP'. Updating configuration..."

        # Update main.cf
        postconf -e "mynetworks = 127.0.0.0/8 [::ffff:127.0.0.0]/104 [::1]/128 $NEW_IP"
        
        # Update transport maps
        echo "$RELAY_FOR_DOMAIN smtp:[$NEW_IP]:$CLIENT_PORT" > /etc/postfix/transport
        postmap /etc/postfix/transport

        # Reload postfix
        postfix reload
        
        echo "✅ Configuration updated and Postfix reloaded."
        CURRENT_IP=$NEW_IP
    fi
done
