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
