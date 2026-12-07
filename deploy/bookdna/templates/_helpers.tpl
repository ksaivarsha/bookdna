{{/*
_helpers.tpl: reusable snippets. Files starting with "_" are not rendered as
Kubernetes objects; they only define named templates used by the others.
*/}}

{{/* Labels on every object, so `kubectl get all -l app.kubernetes.io/instance=bookdna` finds them. */}}
{{- define "bookdna.labels" -}}
app.kubernetes.io/name: bookdna
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{/* Selector labels: how a Service or Deployment finds its pods. Must never change after install. */}}
{{- define "bookdna.selector" -}}
app.kubernetes.io/name: bookdna
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
Pre-flight check: stop `helm install/upgrade` before it changes anything if the
API-key Secret (or its ANTHROPIC_API_KEY key) is missing. Without this, a typo
in secret.name only shows up after the old backend pod has been stopped
(strategy: Recreate), as a pod stuck in CreateContainerConfigError. See
docs/k8s-rca.md.

`lookup` reads live objects from the cluster. In `helm template` and
`--dry-run=client` there's no cluster and lookup returns nothing, so the check
only runs when it can see kube-system (meaning it's really connected).
*/}}
{{- define "bookdna.checkSecret" -}}
{{- if lookup "v1" "Namespace" "" "kube-system" -}}
{{- $secret := lookup "v1" "Secret" .Release.Namespace .Values.secret.name -}}
{{- if not $secret -}}
{{- fail (printf "Secret %q not found in namespace %q. Create it first: deploy/create-secret.sh backend/.env  (or fix secret.name)" .Values.secret.name .Release.Namespace) -}}
{{- end -}}
{{- if not (hasKey $secret.data "ANTHROPIC_API_KEY") -}}
{{- fail (printf "Secret %q has no ANTHROPIC_API_KEY key" .Values.secret.name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
