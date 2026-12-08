# Helm template rendered into a Kubernetes Deployment (packaged inside chart.tgz)
apiVersion: apps/v1
kind: Deployment
metadata:
  # Release name supplied to helm install (for example: d10-helm)
  name: {{ .Release.Name | quote }}
spec:
  # Replica count read from values.yaml or --set replicas=...
  replicas: {{ .Values.replicas }}
  selector:
    matchLabels:
      app: {{ .Release.Name | quote }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name | quote }}
    spec:
      # This application does not need Kubernetes API credentials
      automountServiceAccountToken: false
      # Use the default seccomp profile under OpenShift restricted-v2 SCC
      securityContext:
        seccompProfile:
          type: RuntimeDefault
      containers:
      - name: web
        image: {{ .Values.image | quote }}
        ports:
        # Unprivileged port used by ubi9/httpd-24
        - containerPort: 8080
        # Requests reserve capacity; limits cap maximum usage
        resources:
          requests:
            cpu: 10m
            memory: 32Mi
          limits:
            cpu: 200m
            memory: 128Mi
        securityContext:
          allowPrivilegeEscalation: false
          capabilities:
            drop:
            - ALL
          runAsNonRoot: true
        env:
        # Environment injected from values.yaml or --set environment=test
        - name: APP_ENV
          value: {{ .Values.environment | quote }}
        # tcpSocket checks port 8080 so httpd-24 is Ready even without an index.html
        readinessProbe:
          tcpSocket:
            port: 8080
          periodSeconds: 5
