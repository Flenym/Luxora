ARG RUNTIME_NODE_IMAGE=gcr.io/distroless/nodejs22-debian13:nonroot@sha256:985b7a195968208e02e7af9713e0941b395b71a0cc861f218991076a73a28533
FROM ${RUNTIME_NODE_IMAGE}

ENV NODE_ENV=development \
    PORT=8081

WORKDIR /app
COPY --chown=65532:65532 tools/otp-console/server.mjs ./server.mjs

USER 65532:65532
EXPOSE 8081
CMD ["server.mjs"]
