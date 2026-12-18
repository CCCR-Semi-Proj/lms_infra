# policies

`aws-load-balancer-controller.json`은 ALB Controller 공식 IAM 정책이다. 설치할 차트의 컨트롤러 버전과 같은 태그에서 받는다.

```bash
curl -o terraform/policies/aws-load-balancer-controller.json \
  https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/<컨트롤러 버전 태그>/docs/install/iam_policy.json
```

이 파일이 없으면 `terraform validate`·`plan`이 실패한다.
