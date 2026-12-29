FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY bin/cluster-browser /usr/local/bin/cluster-browser
RUN chmod +x /usr/local/bin/cluster-browser
ENTRYPOINT ["/usr/local/bin/cluster-browser"]
CMD ["mcp"]
