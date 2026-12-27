let
  # Keep analytics dependencies out of the live cluster image.
  recorderPython = ps: with ps; [
    polars
    httpx
    certifi
    pytest
    ruff
    pytest-xdist
    pytest-timeout
    lz4
    boto3
  ];
  pythonFor = pkgs: pkgs.python313.withPackages recorderPython;
  fabricPythonFor = pkgs: pkgs.python313.withPackages (ps: recorderPython ps ++ (with ps; [
    numpy
    scipy
    duckdb
    pyarrow
    pydantic
    pyyaml
    types-pyyaml
    zstandard
    tantivy
    mcp
    xarray
  ]));
in
{
  inherit
    recorderPython
    pythonFor
    fabricPythonFor
    ;
}
