FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN groupadd -g 1001 syspet && useradd -u 1001 -g 1001 -M -s /usr/sbin/nologin syspet
WORKDIR /app
COPY server.py ./
COPY public ./public
USER 1001:1001
EXPOSE 8080
CMD ["python3", "server.py"]
