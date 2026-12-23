# LiteLLM 프록시. 버전은 lms_backend의 litellm 라이브러리(uv.lock)와 맞춘다.
# 공식 이미지는 3.8GB라 노드 디스크(20GB)가 부족해질 수 있어, 필요한 것만 설치한다(DB·관리 화면은 쓰지 않는다).
FROM python:3.13-slim
RUN pip install --no-cache-dir "litellm[proxy]==1.114.2" boto3
COPY config.yaml /app/config.yaml
USER 65532:65532
ENV HOME=/tmp PYTHONDONTWRITEBYTECODE=1
EXPOSE 4000
CMD ["litellm", "--config", "/app/config.yaml", "--port", "4000"]
