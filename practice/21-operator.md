# 21. Inspect a CRD and observe reconciliation

**12 minutes.** Use the [shared setup](README.md) with lab 21. Use a disposable cluster with a functioning cert-manager installation and webhook. The page on [self-signed issuers](https://cert-manager.io/docs/configuration/selfsigned/) helps. Run the checks on Linux with OpenSSL and GNU base64. Do not install or remove cluster-wide components during this task. Use a disposable self-signed certificate only.

## Task

1. Discover the API group, served versions and scope of the Certificate CRD. Use the live schema to identify the required fields for a Certificate. Record how a CRD differs from a controller.
2. Create a namespaced SelfSigned Issuer named local and a Certificate named web using that issuer. Request web.cka21.test as a DNS name and use Secret web-tls. Set a nonempty subject organization.
3. Wait for readiness. Record the certificate revision and the DNS names from the public certificate. Add api.cka21.test to the request while keeping the original name. Observe reconciliation without editing the generated Secret.

<details><summary>Check after the timer</summary>

```bash
kubectl get crd certificates.cert-manager.io -o jsonpath='{.spec.scope}{" "}{.spec.versions[?(@.served==true)].name}{"\n"}'
kubectl -n "$NS" get issuer local
kubectl -n "$NS" describe certificate web
kubectl -n "$NS" get secret web-tls -o jsonpath='{.type}{"\n"}'
kubectl -n "$NS" get secret web-tls -o jsonpath='{.data.tls\.crt}' | base64 -d | openssl x509 -noout -ext subjectAltName
```

Expect a namespaced CRD, Ready issuer and certificate, an increased revision, Secret type kubernetes.io/tls and both DNS names. Check the public certificate only. If issuance stalls, inspect CertificateRequest conditions and namespace events.

</details>

Use shared cleanup. Leave the CRDs and operator intact.

Next attempt: use a missing issuer name, diagnose the pending request and correct the reference.
