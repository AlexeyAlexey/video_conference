defmodule StreamServer.TestKeys do
  def generate_pair(params \\ {:rsa, 2048}) do
    jwk = JOSE.JWK.generate_key(params)
    {_kty, private_pem} = JOSE.JWK.to_pem(jwk)
    {_kty, public_pem} = JOSE.JWK.to_pem(JOSE.JWK.to_public(jwk))

    {private_pem, public_pem}
  end
end
