# Use Red Hat UBI 9 Apache HTTP Server image (runs as non-root on port 8080)
FROM registry.access.redhat.com/ubi9/httpd-24:latest
# Copy the local index.html into Apache's document root
COPY index.html /var/www/html/index.html
# Document the unprivileged port Apache listens on in OpenShift
EXPOSE 8080
