FROM hashicorp/vault:1.21.2@sha256:eb0ba6836e8d4699b7a1e8ca70d8433f7b87dcd067e6d82dff237d3ed2600ea0

COPY vault-unseal.sh /vault-unseal.sh
RUN chmod a+x /vault-unseal.sh

ENTRYPOINT ["/vault-unseal.sh"]
